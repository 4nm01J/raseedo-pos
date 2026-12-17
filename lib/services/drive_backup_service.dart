// =============================================================================
// GOOGLE DRIVE BACKUP & REAL-TIME SYNC SERVICE (`services/drive_backup_service.dart`)
// Kya karta hai: Customer bills ke PDFs aur JSON history backup ko Google Drive ke `"Billing App Invoices"` folder me real-time sync, upload, aur restore karta hai.
// Kaise kaam karta hai:
// 1. OAuth2 token ko 40 minutes tak memory me cache rakhta hai taaki background sync par baar-baar Play Services IPC call na ho.
// 2. Drive par existing files ko paginated query (`nextPageToken`) se fetch karke O(1) HashMaps (`byFileId`, `byBillId`, `byLowerName`) me index kar leta hai.
// 3. Pending bills (with customer name) ko Drive par upload karta hai, aur jab wo Paid mark hote hain toh Drive par unki PDF aur filename (`_PAID.pdf`) update kar deta hai.
// Core Logic:
// - Hazaaron (10,000+) bills hone par bhi O(1) map lookup aur pre-compiled RegExps ki wajah se Drive comparison 1-2ms me poora ho jata hai (pehle O(N*M) nested loop tha).
// - Paginated file listing ensure karti hai ki 1,000 se zyada bills Drive par hone par bhi koi duplicate upload na ho.
// =============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:extension_google_sign_in_as_googleapis_auth/extension_google_sign_in_as_googleapis_auth.dart';

import '../models/bill.dart';
import 'db_helper.dart';
import 'google_sign_in_service.dart';

// ------------------------------------------------------------
// DRIVE SYNC RESULT MODEL (`DriveSyncResult`)
// Kya karta hai: Ek Google Drive sync operation ka result summary (kitne Pending upload hue, kitne Paid update hue, kitne skip hue) hold karta hai.
// Kaise kaam karta hai: Immutable value object ki tarah `BillingProvider` ko status aur message return karta hai.
// Core Logic: UI me user ko clear feedback message dikhane me kaam aata hai.
// ------------------------------------------------------------
class DriveSyncResult {
  final bool success;
  final int uploadedPendingCount;
  final int updatedPaidCount;
  final int skippedAlreadyUploadedCount;
  final String message;

  const DriveSyncResult({
    required this.success,
    this.uploadedPendingCount = 0,
    this.updatedPaidCount = 0,
    this.skippedAlreadyUploadedCount = 0,
    required this.message,
  });
}

// ------------------------------------------------------------
// CLOUD BACKUP AVAILABILITY INFO (`CloudBackupInfo`)
// Kya karta hai: Google Drive par is account ke liye koi backup (.db, business profile + logo, ya bills JSON) maujood hai ya nahi, aur kab update hua tha — ye info return karta hai.
// ------------------------------------------------------------
class CloudBackupInfo {
  final bool hasDatabaseBackup;
  final bool hasBusinessProfile;
  final bool hasBillsJsonBackup;
  final DateTime? lastModified;
  final String? accountEmail;

  const CloudBackupInfo({
    this.hasDatabaseBackup = false,
    this.hasBusinessProfile = false,
    this.hasBillsJsonBackup = false,
    this.lastModified,
    this.accountEmail,
  });

  bool get hasAnyBackup =>
      hasDatabaseBackup || hasBusinessProfile || hasBillsJsonBackup;
}

// ------------------------------------------------------------
// REMOTE DRIVE BILL FILE METADATA (`_RemoteDriveBillFile`)
// Kya karta hai: Google Drive par pehle se maujood ek invoice PDF file ka metadata (`fileId`, `name`, `billId`, `paymentStatus`) represent karta hai.
// Kaise kaam karta hai: `_listRemoteInvoiceFiles` Drive API se files list karke is class ke objects banata hai.
// Core Logic: Local `Bill` ko Drive ki remote file se fast match karne ke liye use hota hai.
// ------------------------------------------------------------
class _RemoteDriveBillFile {
  final String fileId;
  final String name;
  final String? billId;
  final String paymentStatus;

  const _RemoteDriveBillFile({
    required this.fileId,
    required this.name,
    this.billId,
    required this.paymentStatus,
  });
}

// ------------------------------------------------------------
// REMOTE FILES O(1) LOOKUP INDEX (`_RemoteFilesIndex`)
// Kya karta hai: Remote Drive files ko `fileId`, `billId`, aur lowercase `name` ke Maps me index karta hai.
// Kaise kaam karta hai: Single pass me 3 HashMaps populate karta hai taaki kisi bhi local bill ke liye matching Drive file O(1) constant time me mil jaye.
// Core Logic: Agar 5,000 bills local hon aur 5,000 Drive par, toh nested loop ke 2,50,00,000 comparisons ke bajay sirf 5,000 O(1) map lookups hote hain!
// ------------------------------------------------------------
class _RemoteFilesIndex {
  final Map<String, _RemoteDriveBillFile> byFileId = {};
  final Map<String, _RemoteDriveBillFile> byBillId = {};
  final Map<String, _RemoteDriveBillFile> byLowerName = {};

  _RemoteFilesIndex(List<_RemoteDriveBillFile> files) {
    for (final rf in files) {
      byFileId[rf.fileId] = rf;
      if (rf.billId != null && rf.billId!.isNotEmpty) {
        byBillId.putIfAbsent(rf.billId!, () => rf);
      }
      byLowerName.putIfAbsent(rf.name.toLowerCase(), () => rf);
    }
  }
}

class DriveBackupService {
  // Singleton constructor جو auth events listener start karta hai.
  DriveBackupService._() {
    _listenToAuthEvents();
  }

  static final DriveBackupService _instance = DriveBackupService._();

  factory DriveBackupService() => _instance;

  static final GoogleSignIn _googleSignIn = GoogleSignInService.instance;

  // Pre-compiled regular expressions aur DateFormat taaki loops ke andar baar-baar RegExp compile na ho.
  static final RegExp _unsafeFileCharsRegex = RegExp(r'[\\/:*?"<>|]');
  static final RegExp _whitespaceRegex = RegExp(r'\s+');
  static final RegExp _legacyNonWordRegex = RegExp(r'[^\w\s-]');
  static final RegExp _billIdInNameRegex = RegExp(r'_Bill-(\d+)_');
  static final DateFormat _fileDateFormatter = DateFormat('yyyy-MM-dd');

  GoogleSignInAccount? _account;
  GoogleSignInClientAuthorization? _cachedAuth;
  DateTime? _cachedAuthTime;
  bool _isDriveAuthorized = false;
  String? _cachedFolderId;
  String? _cachedBackupFileId;
  String? _cachedBusinessProfileFileId;
  String? lastError;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _authEventsSub;
  Future<bool>? _restoreInFlight;

  static const List<String> _driveScopes = GoogleSignInService.driveScopes;

  static const String _invoiceFolderName = 'Billing App Invoices';
  static const String _backupFileName = 'billing_app_history_backup.json';
  static const String _businessProfileFileName = 'raseedo_business_profile.json';

  // ---------------------------------------------------------------------------
  // AUTH EVENTS LISTENER (`_listenToAuthEvents`)
  // Kya karta hai: Google Sign-In ke real-time authentication events sunta hai.
  // Kaise kaam karta hai: Jab naya user sign-in karta hai aur email change hota hai, toh purana cached folder ID aur auth token clear karke naya account set kar leta hai.
  // Core Logic: Account switch hone par galat Drive folder ya token use hone se rokta hai.
  // ---------------------------------------------------------------------------
  void _listenToAuthEvents() {
    try {
      _authEventsSub ??= _googleSignIn.authenticationEvents.listen(
        (GoogleSignInAuthenticationEvent event) {
          switch (event) {
            case GoogleSignInAuthenticationEventSignIn():
              if (_account?.email != event.user.email) {
                _cachedFolderId = null;
                _cachedBackupFileId = null;
                _cachedBusinessProfileFileId = null;
                _cachedAuth = null;
                _cachedAuthTime = null;
              }
              _account = event.user;
              break;
            case GoogleSignInAuthenticationEventSignOut():
              break;
          }
        },
        onError: (Object e) {
          debugPrint('GOOGLE AUTH STREAM ERROR: $e');
        },
      );
    } catch (e) {
      debugPrint('GOOGLE AUTH STREAM LISTEN ERROR: $e');
    }
  }

  /// Active Google account ko manually set karta hai aur user badalne par cache reset karta hai.
  void setGoogleAccount(GoogleSignInAccount account) {
    if (_account?.email != account.email) {
      _cachedFolderId = null;
      _cachedBackupFileId = null;
                _cachedBusinessProfileFileId = null;
      _cachedAuth = null;
      _cachedAuthTime = null;
    }
    _account = account;
  }

  // Getters current account aur Drive authorization state ke liye
  GoogleSignInAccount? get currentAccount => _account;

  bool get isSignedIn => _account != null;

  bool get isDriveAuthorized => _isDriveAuthorized;

  String? get signedInEmail => _account?.email;

  String? get signedInDisplayName => _account?.displayName;

  /// Check karta hai ki memory me ya SQLite `user_session` table me active Google login session hai ya nahi.
  Future<bool> _hasActiveOrPersistedSession() async {
    if (_account != null) return true;
    try {
      final session = await DBHelper.getSession();
      final email = session?['email']?.toString().trim();
      return email != null && email.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // RESTORE SESSION (`restoreSession`, `_performRestoreSession`)
  // Kya karta hai: Saved Google session ke liye silently Drive scopes check karta hai.
  // Kaise kaam karta hai: `_restoreInFlight` lock use karta hai taaki ek saath multiple restore calls na chalein.
  // Core Logic: Silent scope check (`authorizationForScopes`) use karta hai jo user ko bina disturb kiye background token le aata hai.
  // ---------------------------------------------------------------------------
  Future<bool> restoreSession() async {
    if (_restoreInFlight != null) {
      return _restoreInFlight!;
    }

    _restoreInFlight = _performRestoreSession();
    try {
      return await _restoreInFlight!;
    } finally {
      _restoreInFlight = null;
    }
  }

  Future<bool> _performRestoreSession() async {
    try {
      await GoogleSignInService.initialize();
      _listenToAuthEvents();

      final hasSession = await _hasActiveOrPersistedSession();
      if (!hasSession) return false;

      try {
        final auth = await _googleSignIn.authorizationClient
            .authorizationForScopes(_driveScopes);
        if (auth != null) {
          _cachedAuth = auth;
          _cachedAuthTime = DateTime.now();
          _isDriveAuthorized = true;
        }
      } catch (e) {
        debugPrint('DRIVE SILENT SCOPE CHECK: $e');
      }

      return true;
    } catch (e) {
      debugPrint('DRIVE SILENT RESTORE ERROR: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // ENSURE DRIVE AUTHORIZED (`ensureDriveAuthorized`)
  // Kya karta hai: Google Drive API (`drive.file` scope) ke liye valid OAuth2 authorization token return karta hai.
  // Kaise kaam karta hai: Agar cached token 40 minutes se kam purana hai toh seedha memory se return karta hai; warna pehle silent check karta hai aur `interactive == true` hone par permission prompt dikhata hai.
  // Core Logic: 40-minute token caching se background bill uploads ekdam instant aur battery/network friendly rehte hain.
  // ---------------------------------------------------------------------------
  Future<GoogleSignInClientAuthorization?> ensureDriveAuthorized({
    bool interactive = true,
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _cachedAuth != null &&
        _cachedAuthTime != null &&
        DateTime.now().difference(_cachedAuthTime!).inMinutes < 40) {
      _isDriveAuthorized = true;
      return _cachedAuth;
    }

    GoogleSignInClientAuthorization? authorization;

    final authClient =
        _account?.authorizationClient ?? _googleSignIn.authorizationClient;

    if (!forceRefresh) {
      try {
        authorization = await authClient.authorizationForScopes(
          _driveScopes,
        );
      } catch (e) {
        debugPrint(
          'DRIVE SILENT SCOPE CHECK EXCEPTION (will prompt if interactive): $e',
        );
        authorization = null;
      }
    }

    if (authorization == null && interactive) {
      try {
        await Future.delayed(const Duration(milliseconds: 200));
        authorization = await authClient.authorizeScopes(
          _driveScopes,
        );
      } catch (e) {
        lastError = GoogleSignInService.formatAuthError(e);
        debugPrint('DRIVE INTERACTIVE SCOPE AUTHORIZATION ERROR: $e');
        _isDriveAuthorized = false;
        return null;
      }
    }

    if (authorization != null) {
      _cachedAuth = authorization;
      _cachedAuthTime = DateTime.now();
      _isDriveAuthorized = true;
    } else {
      _isDriveAuthorized = false;
    }
    return authorization;
  }

  // ---------------------------------------------------------------------------
  // CONNECT GOOGLE ACCOUNT (`connect`)
  // Kya karta hai: User ko interactively Google account se sign-in karata hai aur Drive scope authorize karta hai.
  // Kaise kaam karta hai: `_googleSignIn.authenticate` call karta hai, SQLite me session save karta hai, aur `ensureDriveAuthorized` run karta hai.
  // Core Logic: Login aur Drive permission dono ek hi smooth flow me complete ho jate hain.
  // ---------------------------------------------------------------------------
  Future<bool> connect({bool authorizeDriveScopes = true}) async {
    lastError = null;
    try {
      await GoogleSignInService.initialize();
      _listenToAuthEvents();

      if (!GoogleSignInService.supportsAuthenticate) {
        lastError = 'Google Sign-In is not supported on this platform.';
        return false;
      }

      final account = await _googleSignIn.authenticate(
        scopeHint: _driveScopes,
      );

      if (_account?.email != account.email) {
        _cachedFolderId = null;
        _cachedBackupFileId = null;
                _cachedBusinessProfileFileId = null;
        _cachedAuth = null;
        _cachedAuthTime = null;
      }
      _account = account;

      try {
        await DBHelper.saveSession(
          email: account.email,
          displayName: account.displayName ?? account.email,
        );
      } catch (_) {}

      if (authorizeDriveScopes) {
        final auth = await ensureDriveAuthorized(interactive: true);
        if (auth == null) {
          lastError ??=
              'Signed in as ${account.email}, but Google Drive permission was not granted.';
        }
      }

      return true;
    } catch (e) {
      lastError = GoogleSignInService.formatAuthError(e);
      debugPrint('DRIVE CONNECT ERROR: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // GET AUTHENTICATED DRIVE API CLIENT (`_getDriveApi`)
  // Kya karta hai: Authenticated `drive.DriveApi` client banata hai jisse Drive par files read/write ki ja sakein.
  // Kaise kaam karta hai: Session check karta hai, OAuth authorization leta hai, aur `authorization.authClient` se `DriveApi` construct karta hai.
  // Core Logic: Agar background sync (`interactive: false`) chal raha ho aur user logged-in na ho, toh bina koi popup dikhaye quietly `null` return kar deta hai.
  // ---------------------------------------------------------------------------
  Future<drive.DriveApi?> _getDriveApi({
    bool interactive = true,
    bool forceRefresh = false,
  }) async {
    lastError = null;
    try {
      await GoogleSignInService.initialize();

      final hasSession = await _hasActiveOrPersistedSession();

      if (!hasSession) {
        if (!interactive) {
          lastError = 'Please sign in with Google to upload bills to Drive.';
          return null;
        }
        final connected = await connect(authorizeDriveScopes: true);
        if (!connected) {
          return null;
        }
      }

      var authorization = await ensureDriveAuthorized(
        interactive: interactive,
        forceRefresh: forceRefresh,
      );

      if (authorization == null && interactive && _account == null) {
        final connected = await connect(authorizeDriveScopes: true);
        if (connected) {
          authorization = await ensureDriveAuthorized(
            interactive: true,
            forceRefresh: false,
          );
        }
      }

      if (authorization == null) {
        lastError ??=
            'Google Drive permission was denied or could not be authorized.';
        return null;
      }

      final client = authorization.authClient(
        scopes: _driveScopes,
      );

      return drive.DriveApi(client);
    } catch (e) {
      lastError = GoogleSignInService.formatAuthError(e);
      debugPrint('DRIVE AUTH ERROR: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // GET OR CREATE INVOICE FOLDER (`_getOrCreateInvoiceFolder`)
  // Kya karta hai: Google Drive par `"Billing App Invoices"` naam ka folder dhoondhta hai, aur agar na mile toh naya create karta hai.
  // Kaise kaam karta hai: Pehle `_cachedFolderId` check karta hai; agar null ho toh Drive API se folder query/create karke `_cachedFolderId` me cache kar leta hai.
  // Core Logic: Folder ID cache hone se har bill upload par extra folder lookup network request nahi lagti.
  // ---------------------------------------------------------------------------
  /// Read-only check: Drive par `"Billing App Invoices"` folder dhoondhta hai bina naya folder create kiye.
  Future<String?> _findInvoiceFolder(drive.DriveApi driveApi) async {
    if (_cachedFolderId != null && _cachedFolderId!.isNotEmpty) {
      return _cachedFolderId;
    }
    try {
      final result = await driveApi.files.list(
        q: "name = '$_invoiceFolderName' "
            "and mimeType = 'application/vnd.google-apps.folder' "
            "and trashed = false",
        spaces: 'drive',
        $fields: 'files(id,name)',
      );
      if (result.files != null && result.files!.isNotEmpty) {
        _cachedFolderId = result.files!.first.id;
        return _cachedFolderId;
      }
      return null;
    } catch (e) {
      debugPrint('DRIVE FIND FOLDER ERROR: $e');
      return null;
    }
  }

  Future<String?> _getOrCreateInvoiceFolder(
    drive.DriveApi driveApi,
  ) async {
    if (_cachedFolderId != null && _cachedFolderId!.isNotEmpty) {
      return _cachedFolderId;
    }

    try {
      final result = await driveApi.files.list(
        q: "name = '$_invoiceFolderName' "
            "and mimeType = 'application/vnd.google-apps.folder' "
            "and trashed = false",
        spaces: 'drive',
        $fields: 'files(id,name)',
      );

      if (result.files != null && result.files!.isNotEmpty) {
        _cachedFolderId = result.files!.first.id;
        return _cachedFolderId;
      }

      final folder = drive.File()
        ..name = _invoiceFolderName
        ..mimeType = 'application/vnd.google-apps.folder';

      final created = await driveApi.files.create(
        folder,
        $fields: 'id,name',
      );

      _cachedFolderId = created.id;
      return _cachedFolderId;
    } catch (e) {
      _cachedFolderId = null;
      lastError = GoogleSignInService.formatAuthError(e);
      debugPrint('DRIVE FOLDER ERROR: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // BUILD STANDARDIZED DRIVE FILENAME (`buildDriveFileNameForBill`)
  // Kya karta hai: Bill ke liye Google Drive PDF file ka clean naam banata hai (jaise `Rahul_Bill-12_2026-10-28_450.00_PENDING.pdf`).
  // Kaise kaam karta hai: Pre-compiled RegExp se customer name ke illegal characters hatata hai aur Bill ID, Date, Amount aur Status (`PENDING` ya `PAID`) jodta hai.
  // Core Logic: Filename ke end me `_PENDING.pdf` ya `_PAID.pdf` hone se shopkeeper Google Drive kholte hi bina file khole dekh sakta hai ki kaunsa bill Paid hai aur kaunsa Pending!
  // ---------------------------------------------------------------------------
  static String buildDriveFileNameForBill(Bill bill) {
    final rawName = (bill.customerName ?? '').trim();
    var safeCustomer = rawName
        .replaceAll(_unsafeFileCharsRegex, '')
        .replaceAll(_whitespaceRegex, '_')
        .trim();
    if (safeCustomer.isEmpty) {
      safeCustomer = 'Customer_${bill.id}';
    }

    final dateStr = _fileDateFormatter.format(bill.date);
    final amountStr = bill.total.toStringAsFixed(2);
    final statusUpper =
        Bill.normalizePaymentStatus(bill.paymentStatus).toUpperCase();
    return '${safeCustomer}_Bill-${bill.id}_${dateStr}_${amountStr}_$statusUpper.pdf';
  }

  // ---------------------------------------------------------------------------
  // LIST REMOTE INVOICE FILES WITH PAGINATION (`_listRemoteInvoiceFiles`)
  // Kya karta hai: Google Drive ke `"Billing App Invoices"` folder me maujood saari PDF files ki list lata hai.
  // Kaise kaam karta hai: `pageToken` loop ka use karke 1,000 files ke pages tab tak fetch karta hai jab tak `nextPageToken` null na ho jaye (safety limit 20 pages = 20,000 files).
  // Core Logic: Pehle sirf 1 page (1000 files) aata tha; ab agar shopkeeper 10,000+ bills bhi bana le, toh saare remote bills accurately list hote hain aur kabhi duplicate upload nahi hote.
  // ---------------------------------------------------------------------------
  Future<List<_RemoteDriveBillFile>?> _listRemoteInvoiceFiles(
    drive.DriveApi driveApi,
    String folderId,
  ) async {
    try {
      final parsed = <_RemoteDriveBillFile>[];
      String? pageToken;
      int pageCount = 0;
      const int maxPages = 25; // Up to 25,000 remote PDF bills support

      do {
        final result = await driveApi.files.list(
          q: "'$folderId' in parents "
              "and mimeType = 'application/pdf' "
              "and trashed = false",
          spaces: 'drive',
          pageSize: 1000,
          pageToken: pageToken,
          $fields: 'nextPageToken,files(id,name,appProperties)',
        );

        final files = result.files ?? const <drive.File>[];

        for (final f in files) {
          final id = f.id;
          final name = f.name ?? '';
          if (id == null || id.isEmpty) continue;

          String? billId = f.appProperties?['billId'];
          if (billId == null || billId.isEmpty) {
            final match = _billIdInNameRegex.firstMatch(name);
            if (match != null) {
              billId = match.group(1);
            }
          }

          String status = f.appProperties?['paymentStatus'] ?? '';
          if (status.isEmpty) {
            if (name.toUpperCase().endsWith('_PAID.PDF')) {
              status = 'Paid';
            } else {
              status = 'Pending';
            }
          } else {
            status = Bill.normalizePaymentStatus(status);
          }

          parsed.add(
            _RemoteDriveBillFile(
              fileId: id,
              name: name,
              billId: billId,
              paymentStatus: status,
            ),
          );
        }

        pageToken = result.nextPageToken;
        pageCount++;
      } while (
          pageToken != null && pageToken.isNotEmpty && pageCount < maxPages);

      return parsed;
    } catch (e) {
      lastError = GoogleSignInService.formatAuthError(e);
      debugPrint('LIST REMOTE INVOICE FILES ERROR: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // O(1) FAST MATCHING WITH REMOTE DRIVE FILES (`_findMatchingRemoteFile`)
  // Kya karta hai: Local `Bill` ke liye `_RemoteFilesIndex` me se matching remote Drive file O(1) time me dhoondhta hai.
  // Kaise kaam karta hai:
  // 1. Pehle `bill.serverId` ko `index.byFileId` map me check karta hai.
  // 2. Phir `bill.id` ko `index.byBillId` map me check karta hai.
  // 3. Aakhir me legacy filename format ko `index.byLowerName` map me check karta hai.
  // Core Logic: HashMap lookup hone ki wajah se hazaaron bills ki matching 0-1 millisecond me ho jati hai.
  // ---------------------------------------------------------------------------
  _RemoteDriveBillFile? _findMatchingRemoteFile(
    Bill bill,
    _RemoteFilesIndex index,
  ) {
    // 1. Match by stored Drive file ID (serverId) — O(1)
    if (bill.serverId != null && bill.serverId!.isNotEmpty) {
      final byId = index.byFileId[bill.serverId!];
      if (byId != null) return byId;
    }

    // 2. Match by billId in appProperties or `_Bill-<id>_` in filename — O(1)
    final byBill = index.byBillId[bill.id];
    if (byBill != null) return byBill;

    // 3. Fallback match for legacy filenames (`<Customer>_<yyyy-MM-dd>_<amount>.pdf`) — O(1)
    final rawName = (bill.customerName ?? '').trim();
    final safeCustomer = rawName
        .replaceAll(_unsafeFileCharsRegex, '')
        .replaceAll(_whitespaceRegex, '_')
        .trim();
    final dateStr = _fileDateFormatter.format(bill.date);
    final amountStr = bill.total.toStringAsFixed(2);
    final legacyName1 =
        '${safeCustomer}_${dateStr}_$amountStr.pdf'.toLowerCase();
    final match1 = index.byLowerName[legacyName1];
    if (match1 != null) return match1;

    final legacyName2 =
        '${rawName.replaceAll(_legacyNonWordRegex, '').trim()}_${dateStr}_$amountStr.pdf'
            .toLowerCase();
    return index.byLowerName[legacyName2];
  }

  // ---------------------------------------------------------------------------
  // SYNC SINGLE BILL WITH DRIVE (`syncSingleBillWithDrive`)
  // Kya karta hai: Ek single bill ko real-time me Google Drive par upload ya update karta hai.
  // Kaise kaam karta hai: `syncBillsInRealTime([bill], ...)` ko call karta hai.
  // Core Logic: Jab user kisi Pending bill ko Paid mark karta hai ya single bill sync button dabata hai, toh sirf wahi 1 bill check aur upload hota hai.
  // ---------------------------------------------------------------------------
  Future<DriveSyncResult> syncSingleBillWithDrive(
    Bill bill, {
    required Future<Uint8List> Function(Bill) pdfBuilder,
    bool interactive = true,
    bool skipIfAlreadySameStatus = false,
  }) async {
    return syncBillsInRealTime(
      [bill],
      pdfBuilder: pdfBuilder,
      interactive: interactive,
      forceReuploadUnchanged: !skipIfAlreadySameStatus,
    );
  }

  // ---------------------------------------------------------------------------
  // REAL-TIME BATCH SYNC WITH GOOGLE DRIVE (`syncBillsInRealTime`)
  // Kya karta hai: Bills list ko Google Drive ke `"Billing App Invoices"` folder ke saath real-time sync karta hai.
  // Kaise kaam karta hai:
  // 1. Pehle remote files fetch karke `_RemoteFilesIndex` (O(1) lookup map) banata hai.
  // 2. Jo Pending bills pehle se Pending status me Drive par hain unhe 0ms me skip karta hai.
  // 3. Naye Pending bills (jinme customer name ho) ko Drive par upload karta hai.
  // 4. Jo bills pehle Pending upload hue the aur ab Paid mark ho chuke hain, unki Drive PDF ko Paid status ke saath update karta hai.
  // 5. Concurrency = 3 ke parallel chunks me upload chala kar JSON backup file bhi update kar deta hai.
  // Core Logic: Fast O(1) indexing + parallel chunking se bade bill volumes par bhi sync super fast aur stable rehta hai.
  // ---------------------------------------------------------------------------
  Future<DriveSyncResult> syncBillsInRealTime(
    List<Bill> bills, {
    required Future<Uint8List> Function(Bill) pdfBuilder,
    bool interactive = false,
    bool forceReuploadUnchanged = false,
    bool includeAllBills = false,
  }) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      final driveApi = await _getDriveApi(
        interactive: interactive,
        forceRefresh: attempt > 0,
      );

      if (driveApi == null) {
        return DriveSyncResult(
          success: false,
          message: lastError ?? 'Could not connect to Google Drive.',
        );
      }

      try {
        final folderId = await _getOrCreateInvoiceFolder(driveApi);
        if (folderId == null) {
          if (attempt == 0) {
            _cachedFolderId = null;
            continue;
          }
          return DriveSyncResult(
            success: false,
            message:
                lastError ?? 'Could not access Google Drive invoice folder.',
          );
        }

        // Paginated real-time query se Google Drive ke saare existing bill PDFs lata hai.
        final remoteFiles = await _listRemoteInvoiceFiles(driveApi, folderId);
        if (remoteFiles == null) {
          if (attempt == 0) {
            _cachedFolderId = null;
            continue;
          }
          return DriveSyncResult(
            success: false,
            message:
                lastError ?? 'Failed to check existing bills on Google Drive.',
          );
        }

        // Remote files ko O(1) HashMaps me index karta hai.
        final remoteIndex = _RemoteFilesIndex(remoteFiles);

        int uploadedPendingCount = 0;
        int updatedPaidCount = 0;
        int skippedCount = 0;

        final List<Future<void> Function()> tasks = [];

        for (final bill in bills) {
          if (!includeAllBills && !bill.hasCustomerName) {
            continue;
          }

          final existingRemote = _findMatchingRemoteFile(bill, remoteIndex);

          if (bill.isPending) {
            // Case 1: Bill Pending hai aur customer name maujood hai.
            if (existingRemote != null &&
                existingRemote.paymentStatus.toLowerCase() == 'pending' &&
                !forceReuploadUnchanged) {
              // Drive par pehle se Pending status me maujood hai -> Skip!
              bill.serverId = existingRemote.fileId;
              bill.driveSyncedStatus = 'Pending';
              skippedCount++;
              continue;
            }

            tasks.add(() async {
              final pdfBytes = await pdfBuilder(bill);
              final fileName = buildDriveFileNameForBill(bill);
              final media = drive.Media(
                Stream<List<int>>.fromIterable([pdfBytes]),
                pdfBytes.length,
                contentType: 'application/pdf',
              );
              final props = <String, String>{
                'billId': bill.id,
                'paymentStatus': 'Pending',
                'customerName': bill.customerName ?? '',
              };

              if (existingRemote != null) {
                final updated = await driveApi.files.update(
                  drive.File()
                    ..name = fileName
                    ..mimeType = 'application/pdf'
                    ..appProperties = props,
                  existingRemote.fileId,
                  uploadMedia: media,
                  $fields: 'id,name',
                );
                bill.serverId = updated.id ?? existingRemote.fileId;
                bill.driveSyncedStatus = 'Pending';
              } else {
                final created = await driveApi.files.create(
                  drive.File()
                    ..name = fileName
                    ..mimeType = 'application/pdf'
                    ..parents = [folderId]
                    ..appProperties = props,
                  uploadMedia: media,
                  $fields: 'id,name',
                );
                bill.serverId = created.id;
                bill.driveSyncedStatus = 'Pending';
              }
              uploadedPendingCount++;
            });
          } else if (bill.isPaid) {
            // Case 2: Bill Paid hai. Agar includeAllBills == true hai toh sabhi Paid bills upload honge; warna sirf jo pehle Pending upload hue the wo update honge.
            if (existingRemote != null) {
              if (existingRemote.paymentStatus.toLowerCase() == 'paid' &&
                  !forceReuploadUnchanged) {
                bill.serverId = existingRemote.fileId;
                bill.driveSyncedStatus = 'Paid';
                skippedCount++;
                continue;
              }

              tasks.add(() async {
                final pdfBytes = await pdfBuilder(bill);
                final fileName = buildDriveFileNameForBill(bill);
                final media = drive.Media(
                  Stream<List<int>>.fromIterable([pdfBytes]),
                  pdfBytes.length,
                  contentType: 'application/pdf',
                );
                final props = <String, String>{
                  'billId': bill.id,
                  'paymentStatus': 'Paid',
                  'customerName': bill.customerName ?? '',
                };

                final updated = await driveApi.files.update(
                  drive.File()
                    ..name = fileName
                    ..mimeType = 'application/pdf'
                    ..appProperties = props,
                  existingRemote.fileId,
                  uploadMedia: media,
                  $fields: 'id,name',
                );
                bill.serverId = updated.id ?? existingRemote.fileId;
                bill.driveSyncedStatus = 'Paid';
                updatedPaidCount++;
              });
            } else if (includeAllBills) {
              tasks.add(() async {
                final pdfBytes = await pdfBuilder(bill);
                final fileName = buildDriveFileNameForBill(bill);
                final media = drive.Media(
                  Stream<List<int>>.fromIterable([pdfBytes]),
                  pdfBytes.length,
                  contentType: 'application/pdf',
                );
                final props = <String, String>{
                  'billId': bill.id,
                  'paymentStatus': 'Paid',
                  'customerName': bill.customerName ?? 'Walk-in',
                };
                final created = await driveApi.files.create(
                  drive.File()
                    ..name = fileName
                    ..mimeType = 'application/pdf'
                    ..parents = [folderId]
                    ..appProperties = props,
                  uploadMedia: media,
                  $fields: 'id,name',
                );
                bill.serverId = created.id;
                bill.driveSyncedStatus = 'Paid';
                updatedPaidCount++;
              });
            }
          }
        }

        // Upload/update tasks ko 3-3 ke parallel batches me execute karta hai taaki network choke na ho aur speed fast rahe.
        const int concurrency = 3;
        for (int i = 0; i < tasks.length; i += concurrency) {
          final end =
              (i + concurrency < tasks.length) ? i + concurrency : tasks.length;
          final batch = tasks.sublist(i, end);
          await Future.wait(batch.map((fn) => fn()));
        }

        // Agar koi bhi bill upload ya update hua hai, toh JSON backup file bhi update karta hai.
        if (uploadedPendingCount > 0 || updatedPaidCount > 0) {
          final backupBills = bills
              .where(
                (b) =>
                    b.hasCustomerName &&
                    (b.isPending || (b.isPaid && b.serverId != null)),
              )
              .map((b) => b.toJson())
              .toList();
          await _uploadBackupWithApi(
            driveApi,
            folderId,
            jsonEncode(backupBills),
          );
        }

        final parts = <String>[];
        if (uploadedPendingCount > 0) {
          parts.add(
            '$uploadedPendingCount pending bill${uploadedPendingCount == 1 ? '' : 's'} uploaded',
          );
        }
        if (updatedPaidCount > 0) {
          parts.add(
            '$updatedPaidCount paid bill${updatedPaidCount == 1 ? '' : 's'} updated on Drive',
          );
        }
        if (skippedCount > 0) {
          parts.add(
            '$skippedCount already on Drive skipped',
          );
        }

        final summaryMsg = parts.isEmpty
            ? 'All eligible bills are already up to date on Google Drive.'
            : 'Google Drive Sync: ${parts.join(', ')}.';

        return DriveSyncResult(
          success: true,
          uploadedPendingCount: uploadedPendingCount,
          updatedPaidCount: updatedPaidCount,
          skippedAlreadyUploadedCount: skippedCount,
          message: summaryMsg,
        );
      } catch (e) {
        _cachedFolderId = null;
        lastError = GoogleSignInService.formatAuthError(e);
        debugPrint('REALTIME SYNC ERROR (attempt ${attempt + 1}): $e');
        if (attempt == 1) {
          return DriveSyncResult(
            success: false,
            message: lastError ?? 'Google Drive sync failed: $e',
          );
        }
      }
    }

    return DriveSyncResult(
      success: false,
      message: lastError ?? 'Google Drive sync failed.',
    );
  }

  // ---------------------------------------------------------------------------
  // UPLOAD JSON BACKUP HELPER (`_uploadBackupWithApi`)
  // Kya karta hai: `billing_app_history_backup.json` file ko Drive folder me create ya update karta hai.
  // Kaise kaam karta hai: Backup file ID ko `_cachedBackupFileId` me cache rakhta hai taaki baar-baar search query na karni pade.
  // Core Logic: App reinstall hone par `restoreFromDrive()` isi JSON file se bill history wapas lata hai.
  // ---------------------------------------------------------------------------
  Future<bool> _uploadBackupWithApi(
    drive.DriveApi driveApi,
    String folderId,
    String jsonData,
  ) async {
    try {
      String? targetFileId = _cachedBackupFileId;

      if (targetFileId == null || targetFileId.isEmpty) {
        final existing = await driveApi.files.list(
          q: "'$folderId' in parents and name = '$_backupFileName' and trashed = false",
          spaces: 'drive',
          $fields: 'files(id,name)',
        );
        if (existing.files != null && existing.files!.isNotEmpty) {
          targetFileId = existing.files!.first.id;
          _cachedBackupFileId = targetFileId;
        }
      }

      final bytes = Uint8List.fromList(utf8.encode(jsonData));
      final media = drive.Media(
        Stream<List<int>>.fromIterable([bytes]),
        bytes.length,
        contentType: 'application/json',
      );

      if (targetFileId != null && targetFileId.isNotEmpty) {
        try {
          await driveApi.files.update(
            drive.File()
              ..name = _backupFileName
              ..mimeType = 'application/json',
            targetFileId,
            uploadMedia: media,
            $fields: 'id,name',
          );
          return true;
        } catch (_) {
          _cachedBackupFileId = null;
                _cachedBusinessProfileFileId = null;
        }
      }

      final created = await driveApi.files.create(
        drive.File()
          ..name = _backupFileName
          ..mimeType = 'application/json'
          ..parents = [folderId],
        uploadMedia: media,
        $fields: 'id,name',
      );
      _cachedBackupFileId = created.id;
      return true;
    } catch (e) {
      debugPrint('BACKUP JSON UPDATE ERROR: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // DIRECT PDF UPLOAD (`uploadInvoicePdf`)
  // Kya karta hai: Kisi pre-built PDF byte array ko diye gaye filename ke saath Google Drive par upload/update karta hai.
  // Kaise kaam karta hai: Existing file name check karke update ya create API call karta hai (up to 2 attempts).
  // Core Logic: Direct PDF upload calls ke liye backward compatibility aur retry resilience provide karta hai.
  // ---------------------------------------------------------------------------
  Future<bool> uploadInvoicePdf(
    Uint8List pdfBytes,
    String fileName, {
    bool interactive = true,
  }) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      final driveApi = await _getDriveApi(
        interactive: interactive,
        forceRefresh: attempt > 0,
      );

      if (driveApi == null) {
        return false;
      }

      try {
        final folderId = await _getOrCreateInvoiceFolder(driveApi);

        if (folderId == null) {
          if (attempt == 0) {
            _cachedFolderId = null;
            continue;
          }
          return false;
        }

        final escapedName =
            fileName.replaceAll('\\', '\\\\').replaceAll("'", "\\'");
        final existing = await driveApi.files.list(
          q: "'$folderId' in parents "
              "and name = '$escapedName' "
              "and trashed = false",
          spaces: 'drive',
          $fields: 'files(id,name)',
        );

        final media = drive.Media(
          Stream<List<int>>.fromIterable([pdfBytes]),
          pdfBytes.length,
          contentType: 'application/pdf',
        );

        if (existing.files != null && existing.files!.isNotEmpty) {
          final fileId = existing.files!.first.id;

          if (fileId != null && fileId.isNotEmpty) {
            await driveApi.files.update(
              drive.File()
                ..name = fileName
                ..mimeType = 'application/pdf',
              fileId,
              uploadMedia: media,
              $fields: 'id,name',
            );

            return true;
          }
        }

        final file = drive.File()
          ..name = fileName
          ..mimeType = 'application/pdf'
          ..parents = [folderId];

        await driveApi.files.create(
          file,
          uploadMedia: media,
          $fields: 'id,name',
        );

        return true;
      } catch (e) {
        _cachedFolderId = null;
        lastError = GoogleSignInService.formatAuthError(e);
        debugPrint('PDF UPLOAD ERROR (attempt ${attempt + 1}): $e');
        if (attempt == 1) {
          return false;
        }
      }
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // UPLOAD & DOWNLOAD JSON BACKUP (`uploadBackup`, `downloadBackup`, `removeVisibleLegacyJsonBackup`)
  // Kya karta hai: JSON history backup ko Drive par upload aur download karta hai.
  // Kaise kaam karta hai: `downloadBackup` stream chunks ko join karke UTF-8 JSON string decode karta hai.
  // Core Logic: Device change hone par saare bills Drive se wapas local SQLite me restore karne ki suvidha deta hai.
  // ---------------------------------------------------------------------------
  Future<bool> uploadBackup(
    String jsonData, {
    bool interactive = true,
  }) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      final driveApi = await _getDriveApi(
        interactive: interactive,
        forceRefresh: attempt > 0,
      );

      if (driveApi == null) {
        return false;
      }

      final folderId = await _getOrCreateInvoiceFolder(driveApi);
      if (folderId == null) {
        if (attempt == 0) {
          _cachedFolderId = null;
          continue;
        }
        return false;
      }

      final ok = await _uploadBackupWithApi(driveApi, folderId, jsonData);
      if (ok) return true;
      _cachedFolderId = null;
    }
    return false;
  }

  Future<String?> downloadBackup({bool interactive = true}) async {
    final driveApi = await _getDriveApi(interactive: interactive);

    if (driveApi == null) {
      return null;
    }

    try {
      final folderId = await _getOrCreateInvoiceFolder(driveApi);
      if (folderId == null) return null;

      final result = await driveApi.files.list(
        q: "'$folderId' in parents and name = '$_backupFileName' and trashed = false",
        spaces: 'drive',
        $fields: 'files(id,name)',
      );

      if (result.files == null || result.files!.isEmpty) {
        lastError =
            'No backup file found in Google Drive folder "$_invoiceFolderName".';
        return null;
      }

      final fileId = result.files!.first.id;

      if (fileId == null) {
        return null;
      }

      final response = await driveApi.files.get(
        fileId,
        downloadOptions: drive.DownloadOptions.fullMedia,
      );

      if (response is drive.Media) {
        final bytes = <int>[];

        await for (final chunk in response.stream) {
          bytes.addAll(chunk);
        }

        return utf8.decode(bytes);
      }

      return null;
    } catch (e) {
      lastError = GoogleSignInService.formatAuthError(e);
      debugPrint('JSON RESTORE ERROR: $e');
      return null;
    }
  }

  Future<bool> removeVisibleLegacyJsonBackup() async {
    final driveApi = await _getDriveApi(interactive: true);

    if (driveApi == null) {
      return false;
    }

    try {
      final result = await driveApi.files.list(
        q: "name = '$_backupFileName' and trashed = false",
        spaces: 'drive',
        $fields: 'files(id,name)',
      );

      if (result.files == null || result.files!.isEmpty) {
        return true;
      }

      for (final file in result.files!) {
        final fileId = file.id;
        if (fileId == null) continue;

        await driveApi.files.update(
          drive.File()..trashed = true,
          fileId,
        );
      }

      return true;
    } catch (e) {
      debugPrint('REMOVE OLD JSON ERROR: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // SIGN OUT & DISPOSE
  // Kya karta hai: User ke sign-out karne par saare cached tokens aur folder IDs clear karta hai.
  // Kaise kaam karta hai: Memory variables ko `null` aur `_isDriveAuthorized = false` set karta hai.
  // Core Logic: Ensure karta hai ki logout ke baad purane account ka koi bhi token memory me na bache.
  // ---------------------------------------------------------------------------
  Future<void> signOut() async {
    _account = null;
    _cachedAuth = null;
    _cachedAuthTime = null;
    _isDriveAuthorized = false;
    _cachedFolderId = null;
    _cachedBackupFileId = null;
                _cachedBusinessProfileFileId = null;
    lastError = null;
  }

  void dispose() {
    _authEventsSub?.cancel();
  }

  static const String _sqliteBackupFileName = 'raseedo_database_backup.db';

  /// Poore SQLite `.db` file (products, web image URLs, bills, settings) ko Google Drive par upload/update karta hai.
  Future<bool> uploadDatabaseBackupFile(
    Uint8List dbBytes, {
    bool interactive = true,
  }) async {
    try {
      final driveApi = await _getDriveApi(interactive: interactive);
      if (driveApi == null) return false;

      final folderId = await _getOrCreateInvoiceFolder(driveApi);
      if (folderId == null || folderId.isEmpty) {
        lastError = 'Could not access Google Drive backup folder.';
        return false;
      }

      final existing = await driveApi.files.list(
        q: "name = '$_sqliteBackupFileName' and '$folderId' in parents and trashed = false",
        spaces: 'drive',
        $fields: 'files(id,name)',
      );

      final media = drive.Media(
        Stream<List<int>>.fromIterable([dbBytes]),
        dbBytes.length,
        contentType: 'application/octet-stream',
      );

      if (existing.files != null && existing.files!.isNotEmpty) {
        final fileId = existing.files!.first.id!;
        await driveApi.files.update(
          drive.File()..name = _sqliteBackupFileName,
          fileId,
          uploadMedia: media,
        );
      } else {
        final fileMeta = drive.File()
          ..name = _sqliteBackupFileName
          ..parents = [folderId];
        await driveApi.files.create(
          fileMeta,
          uploadMedia: media,
        );
      }
      return true;
    } catch (e) {
      lastError = 'Drive DB upload failed: $e';
      debugPrint('DRIVE DB UPLOAD ERROR: $e');
      return false;
    }
  }

  /// Google Drive se saved `raseedo_database_backup.db` file download karke bytes return karta hai.
  Future<Uint8List?> downloadDatabaseBackupFile({
    bool interactive = true,
  }) async {
    try {
      final driveApi = await _getDriveApi(interactive: interactive);
      if (driveApi == null) return null;

      final folderId = await _getOrCreateInvoiceFolder(driveApi);
      if (folderId == null || folderId.isEmpty) {
        lastError = 'Google Drive backup folder not found.';
        return null;
      }

      final existing = await driveApi.files.list(
        q: "name = '$_sqliteBackupFileName' and '$folderId' in parents and trashed = false",
        spaces: 'drive',
        orderBy: 'modifiedTime desc',
        $fields: 'files(id,name,modifiedTime)',
      );

      if (existing.files == null || existing.files!.isEmpty) {
        lastError = 'No database backup file found on Google Drive.';
        return null;
      }

      final fileId = existing.files!.first.id!;
      final response = await driveApi.files.get(
        fileId,
        downloadOptions: drive.DownloadOptions.fullMedia,
      );

      if (response is! drive.Media) {
        lastError = 'Could not read database backup stream from Google Drive.';
        return null;
      }

      final chunks = <int>[];
      await for (final chunk in response.stream) {
        chunks.addAll(chunk);
      }
      return Uint8List.fromList(chunks);
    } catch (e) {
      lastError = 'Drive DB download failed: $e';
      debugPrint('DRIVE DB DOWNLOAD ERROR: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // CHECK CLOUD BACKUP AVAILABILITY (`checkCloudBackupInfo`)
  // Kya karta hai: Signed-in Google account ke Drive folder me check karta hai ki database backup, business profile (shop details + logo), ya bills JSON backup maujood hai ya nahi.
  // ---------------------------------------------------------------------------
  Future<CloudBackupInfo> checkCloudBackupInfo({
    bool interactive = false,
  }) async {
    final accountEmail = signedInEmail;
    try {
      final driveApi = await _getDriveApi(interactive: interactive);
      if (driveApi == null) {
        return CloudBackupInfo(accountEmail: accountEmail);
      }

      final folderId = await _findInvoiceFolder(driveApi);
      if (folderId == null || folderId.isEmpty) {
        return CloudBackupInfo(accountEmail: accountEmail);
      }

      final result = await driveApi.files.list(
        q: "'$folderId' in parents and trashed = false and ("
            "name = '$_sqliteBackupFileName' or "
            "name = '$_businessProfileFileName' or "
            "name = '$_backupFileName')",
        spaces: 'drive',
        $fields: 'files(id,name,modifiedTime)',
      );

      bool hasDb = false;
      bool hasProfile = false;
      bool hasJson = false;
      DateTime? latestModified;

      for (final f in result.files ?? const <drive.File>[]) {
        final name = f.name ?? '';
        if (name == _sqliteBackupFileName) {
          hasDb = true;
        } else if (name == _businessProfileFileName) {
          hasProfile = true;
          _cachedBusinessProfileFileId = f.id;
        } else if (name == _backupFileName) {
          hasJson = true;
          _cachedBackupFileId = f.id;
        }
        final mod = f.modifiedTime;
        if (mod != null &&
            (latestModified == null || mod.isAfter(latestModified))) {
          latestModified = mod;
        }
      }

      return CloudBackupInfo(
        hasDatabaseBackup: hasDb,
        hasBusinessProfile: hasProfile,
        hasBillsJsonBackup: hasJson,
        lastModified: latestModified?.toLocal(),
        accountEmail: accountEmail,
      );
    } catch (e) {
      debugPrint('CHECK CLOUD BACKUP INFO ERROR: $e');
      return CloudBackupInfo(accountEmail: accountEmail);
    }
  }

  // ---------------------------------------------------------------------------
  // UPLOAD BUSINESS PROFILE + LOGO (`uploadBusinessProfile`)
  // Kya karta hai: Shop Name, Address, Owner Phone, UPI ID aur Shop Logo (base64) ko signed-in Google account ke Drive folder me `raseedo_business_profile.json` ke roop me backup karta hai.
  // ---------------------------------------------------------------------------
  Future<bool> uploadBusinessProfile(
    Map<String, dynamic> profileData, {
    bool interactive = false,
  }) async {
    for (int attempt = 0; attempt < 2; attempt++) {
      final driveApi = await _getDriveApi(
        interactive: interactive,
        forceRefresh: attempt > 0,
      );
      if (driveApi == null) return false;

      try {
        final folderId = await _getOrCreateInvoiceFolder(driveApi);
        if (folderId == null || folderId.isEmpty) {
          if (attempt == 0) {
            _cachedFolderId = null;
            continue;
          }
          return false;
        }

        String? targetFileId = _cachedBusinessProfileFileId;
        if (targetFileId == null || targetFileId.isEmpty) {
          final existing = await driveApi.files.list(
            q: "'$folderId' in parents and name = '$_businessProfileFileName' and trashed = false",
            spaces: 'drive',
            $fields: 'files(id,name)',
          );
          if (existing.files != null && existing.files!.isNotEmpty) {
            targetFileId = existing.files!.first.id;
            _cachedBusinessProfileFileId = targetFileId;
          }
        }

        final payload = <String, dynamic>{
          ...profileData,
          if (signedInEmail != null && signedInEmail!.isNotEmpty)
            'accountEmail': signedInEmail,
          'updatedAt': DateTime.now().toIso8601String(),
        };
        final bytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
        final media = drive.Media(
          Stream<List<int>>.fromIterable([bytes]),
          bytes.length,
          contentType: 'application/json',
        );

        if (targetFileId != null && targetFileId.isNotEmpty) {
          try {
            await driveApi.files.update(
              drive.File()
                ..name = _businessProfileFileName
                ..mimeType = 'application/json',
              targetFileId,
              uploadMedia: media,
              $fields: 'id,name',
            );
            return true;
          } catch (_) {
            _cachedBusinessProfileFileId = null;
          }
        }

        final created = await driveApi.files.create(
          drive.File()
            ..name = _businessProfileFileName
            ..mimeType = 'application/json'
            ..parents = [folderId],
          uploadMedia: media,
          $fields: 'id,name',
        );
        _cachedBusinessProfileFileId = created.id;
        return true;
      } catch (e) {
        _cachedFolderId = null;
        lastError = GoogleSignInService.formatAuthError(e);
        debugPrint('UPLOAD BUSINESS PROFILE ERROR (attempt ${attempt + 1}): $e');
        if (attempt == 1) return false;
      }
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // DOWNLOAD BUSINESS PROFILE + LOGO (`downloadBusinessProfile`)
  // Kya karta hai: Google Drive se saved `raseedo_business_profile.json` (shop name, address, phone, UPI, logoBase64) download karke Map return karta hai.
  // ---------------------------------------------------------------------------
  Future<Map<String, dynamic>?> downloadBusinessProfile({
    bool interactive = false,
  }) async {
    try {
      final driveApi = await _getDriveApi(interactive: interactive);
      if (driveApi == null) return null;

      final folderId = await _findInvoiceFolder(driveApi);
      if (folderId == null || folderId.isEmpty) return null;

      final existing = await driveApi.files.list(
        q: "'$folderId' in parents and name = '$_businessProfileFileName' and trashed = false",
        spaces: 'drive',
        orderBy: 'modifiedTime desc',
        $fields: 'files(id,name)',
      );
      if (existing.files == null || existing.files!.isEmpty) return null;

      final fileId = existing.files!.first.id;
      if (fileId == null || fileId.isEmpty) return null;
      _cachedBusinessProfileFileId = fileId;

      final response = await driveApi.files.get(
        fileId,
        downloadOptions: drive.DownloadOptions.fullMedia,
      );
      if (response is! drive.Media) return null;

      final chunks = <int>[];
      await for (final chunk in response.stream) {
        chunks.addAll(chunk);
      }
      final decoded = jsonDecode(utf8.decode(chunks));
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      return null;
    } catch (e) {
      debugPrint('DOWNLOAD BUSINESS PROFILE ERROR: $e');
      return null;
    }
  }
}
