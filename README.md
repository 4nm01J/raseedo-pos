<div align="center">

  <img src="assets/logo.png" alt="Raseedo Logo" width="120" />

  <h1>Raseedo — Cash Memo &amp; POS Print</h1>

  <p>
    <b>Offline-First Retail Billing, Inventory &amp; Thermal POS Application built with Flutter &amp; SQLite</b>
  </p>

  <p>
    <img src="https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
    <img src="https://img.shields.io/badge/Dart-3.11+-0175C2?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
    <img src="https://img.shields.io/badge/SQLite-Offline--First-003B57?style=for-the-badge&logo=sqlite&logoColor=white" alt="SQLite" />
    <img src="https://img.shields.io/badge/Google%20Drive-API%20v3-4285F4?style=for-the-badge&logo=googledrive&logoColor=white" alt="Google Drive API v3" />
    <img src="https://img.shields.io/badge/ESC%2FPOS-58mm%20%26%2080mm-1E293B?style=for-the-badge" alt="ESC/POS Thermal Print" />
  </p>

  <p>
    <a href="#-features-overview">Features</a> &nbsp;&bull;&nbsp;
    <a href="#-app-screenshots">Screenshots</a> &nbsp;&bull;&nbsp;
    <a href="#-google-cloud-console-setup-api--oauth-guide">Google Cloud Setup</a> &nbsp;&bull;&nbsp;
    <a href="#-getting-started">Getting Started</a> &nbsp;&bull;&nbsp;
    <a href="#-project-architecture">Architecture</a> &nbsp;&bull;&nbsp;
    <a href="#-tech-stack">Tech Stack</a>
  </p>

</div>

<hr />

<h2>📌 Overview</h2>

<p>
  <b>Raseedo</b> (<i>Cash Memo &amp; POS Print</i>) is a production-ready, <b>offline-first retail billing and Point-of-Sale (POS)</b> application engineered with <b>Flutter</b> and a unified local <b>SQLite</b> database. Built for fast daily counter operations, Raseedo supports instant billing, Bluetooth ESC/POS thermal receipt printing (58mm &amp; 80mm), A4 PDF invoices with dynamic bill-amount UPI QR codes, 1-tap WhatsApp payment reminders, live sales analytics, and automated Google Drive cloud backup &amp; restore.
</p>

<blockquote>
  <b>Works 100% Offline by Default:</b> Core billing, product catalog, inventory tracking, Bluetooth thermal printing, A4 PDF generation, UPI QR codes, and local <code>.db</code> backups run completely offline with zero API keys required. Google Cloud OAuth setup is only needed if you want to enable <b>Google Sign-In &amp; Google Drive Cloud Backup</b>.
</blockquote>

<hr />

<h2 id="-features-overview">✨ Features Overview</h2>

<table>
  <thead>
    <tr>
      <th align="left" width="28%">Module</th>
      <th align="left" width="72%">Key Capabilities</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td><b>🧾 Fast POS Billing &amp; Split View</b></td>
      <td>Quick product search, instant quick-add items, custom price entry, editable bills anytime, and a toggleable <b>Mobile Split View</b> (plus responsive Tablet/Desktop layouts).</td>
    </tr>
    <tr>
      <td><b>📦 Product Catalog &amp; Inventory</b></td>
      <td>Add single products or <b>Bulk Add</b> multiple items at once, attach custom gallery photos or auto-fetch product images via web search (no API key needed), and toggle live <b>Inventory Management</b> with automatic stock deduction &amp; out-of-stock tracking.</td>
    </tr>
    <tr>
      <td><b>🖨️ Dual-Mode Printing (Thermal + A4 PDF)</b></td>
      <td>Direct Bluetooth <b>58mm (32-char)</b> &amp; <b>80mm (48-char)</b> ESC/POS thermal printer support with 1-tap system print fallback, plus crisp <b>A4 PDF invoices</b> with amount-in-words and custom shop branding.</td>
    </tr>
    <tr>
      <td><b>💳 Dynamic UPI QR &amp; WhatsApp Reminders</b></td>
      <td>Auto-generates exact bill-amount <b>UPI QR codes</b> inside A4 PDFs. Send 1-tap WhatsApp reminders (<b>Bill + Auto Msg</b>, <b>PDF Only</b>, or <b>Message Only</b>) directly to pending customers with device contact picker support.</td>
    </tr>
    <tr>
      <td><b>⏳ Pending Dues &amp; Bill History</b></td>
      <td>Track settled revenue vs. pending customer balances, filter bills by <i>All / Today / Week / Month</i> or status, view customer profiles, mark bills as paid in one tap, and configure auto-cleanup of older paid bills.</td>
    </tr>
    <tr>
      <td><b>📊 Live Sales Dashboard</b></td>
      <td>Real-time KPI cards (Today, Weekly, Monthly, Pending), interactive <b>Revenue Graph</b> (Daily 7D / Weekly 8W / Monthly 6M), <b>Most Sold Products &amp; Price Variants</b> leaderboard, and day-by-day sales breakdown.</td>
    </tr>
    <tr>
      <td><b>☁️ Local &amp; Google Drive Cloud Backup</b></td>
      <td>Export/Import/Share local SQLite <code>.db</code> backups anytime, plus automated <b>Google Drive API v3</b> sync (<i>Only Pending Bills</i> or <i>All Bills</i>) with business profile &amp; logo auto-restore on reinstall.</td>
    </tr>
    <tr>
      <td><b>🎨 Minimalist Dark Fintech UI</b></td>
      <td>Clean slate-dark interface designed for low eye strain during long retail shifts, first-launch business onboarding, and a built-in interactive <b>Feature Guide</b>.</td>
    </tr>
  </tbody>
</table>

<hr />

<h2 id="-app-screenshots">📸 App Screenshots</h2>

<h3>1. Product Catalog &amp; Billing History</h3>

<table>
  <tr>
    <td align="center" width="33%">
      <img src="screenshots/01_manage_products.jpg" alt="Manage Products Catalog" width="240" /><br />
      <b>Manage Products &amp; Live Stock</b><br />
      <sub>Searchable catalog with Total / In Stock / Out of Stock counters &amp; product thumbnails.</sub>
    </td>
    <td align="center" width="33%">
      <img src="screenshots/02_add_to_catalog.jpg" alt="Add Single or Bulk Products" width="240" /><br />
      <b>Single &amp; Bulk Add Catalog</b><br />
      <sub>Add individual items with photos or bulk-add multiple products in one step.</sub>
    </td>
    <td align="center" width="33%">
      <img src="screenshots/03_bill_history.jpg" alt="Bill History and Cloud Sync" width="240" /><br />
      <b>Bill History &amp; Cloud Sync</b><br />
      <sub>Revenue &amp; Pending overview, search/date filters, and Google Drive sync badge.</sub>
    </td>
  </tr>
</table>

<h3>2. Pending Dues, WhatsApp Reminders &amp; Real Thermal Receipt</h3>

<table>
  <tr>
    <td align="center" width="33%">
      <img src="screenshots/04_pending_customers.jpg" alt="Pending Customers Screen" width="240" /><br />
      <b>Pending Customers Manager</b><br />
      <sub>1-tap Bill + Auto Msg, PDF Only, Message Only, and Mark as Paid actions.</sub>
    </td>
    <td align="center" width="33%">
      <img src="screenshots/05_whatsapp_pdf_upi_qr.jpg" alt="WhatsApp Reminder with A4 PDF and UPI QR" width="240" /><br />
      <b>A4 PDF + Dynamic UPI QR + WhatsApp</b><br />
      <sub>Auto-generated A4 invoice with Scan &amp; Pay UPI QR and pre-filled reminder message.</sub>
    </td>
    <td align="center" width="33%">
      <img src="screenshots/09_thermal_receipt_print.jpg" alt="Printed Bluetooth Thermal Receipt" width="240" /><br />
      <b>Live ESC/POS Thermal Print</b><br />
      <sub>Real printed 58mm/80mm thermal cash memo with aligned QTY, Price, and Total.</sub>
    </td>
  </tr>
</table>

<h3>3. Sales Dashboard &amp; Analytics</h3>

<table>
  <tr>
    <td align="center" width="33%">
      <img src="screenshots/06_sales_dashboard_revenue.jpg" alt="Sales Dashboard Revenue Graph" width="240" /><br />
      <b>Revenue KPIs &amp; Trend Graph</b><br />
      <sub>Today, Weekly &amp; Monthly sales cards with Daily (7D), Weekly (8W) &amp; Monthly (6M) charts.</sub>
    </td>
    <td align="center" width="33%">
      <img src="screenshots/07_sales_dashboard_top_products.jpg" alt="Most Sold Products and Price Variants" width="240" /><br />
      <b>Top Products &amp; Price Variants</b><br />
      <sub>Tracks exact product + price combinations ranked by highest quantity sold.</sub>
    </td>
    <td align="center" width="33%">
      <img src="screenshots/08_sales_dashboard_daily_breakdown.jpg" alt="Daily Sales Breakdown" width="240" /><br />
      <b>Pending Dues &amp; Daily Breakdown</b><br />
      <sub>Customer-wise pending tracker and day-by-day bill count, items sold &amp; revenue.</sub>
    </td>
  </tr>
</table>

<hr />

<h2 id="-google-cloud-console-setup-api--oauth-guide">🔑 Google Cloud Console Setup (API &amp; OAuth Guide)</h2>

<p>
  All personal API keys, OAuth Client IDs, and <code>google-services.json</code> credentials have been stripped from this repository for security. To enable <b>Google Sign-In</b> and <b>Google Drive Cloud Backup</b> on your own build, follow these steps on <a href="https://console.cloud.google.com/" target="_blank"><b>console.cloud.google.com</b></a>:
</p>

<h3>Step 1: Create a Google Cloud Project</h3>
<ol>
  <li>Open <a href="https://console.cloud.google.com/" target="_blank">https://console.cloud.google.com/</a> and sign in with your Google account.</li>
  <li>Click the project dropdown at the top-left and select <b>New Project</b>.</li>
  <li>Name your project (e.g., <code>Raseedo POS</code>) and click <b>Create</b>, then select the newly created project.</li>
</ol>

<h3>Step 2: Enable the Google Drive API</h3>
<ol>
  <li>In the left sidebar, go to <b>APIs &amp; Services &rarr; Library</b>.</li>
  <li>Search for <b>Google Drive API</b>.</li>
  <li>Click on it and press <b>Enable</b>.</li>
</ol>

<h3>Step 3: Configure OAuth Consent Screen (Google Auth Platform)</h3>
<ol>
  <li>Navigate to <b>Google Auth Platform &rarr; Overview / Branding</b> (or <i>APIs &amp; Services &rarr; OAuth consent screen</i>).</li>
  <li>Choose User Type: <b>External</b> and fill in the required App Name (<code>Raseedo</code>), User Support Email, and Developer Contact Email.</li>
  <li>Go to <b>Data Access (Scopes) &rarr; Add or Remove Scopes</b> and add:<br />
    <code>https://www.googleapis.com/auth/drive.file</code> <i>(allows the app to access only the backup files it creates — never your other Drive files)</i>.
  </li>
  <li>Go to <b>Audience &rarr; Test users &rarr; Add users</b> and add the Gmail address(es) you will test with (required while the app is in <i>Testing</i> mode).</li>
</ol>

<h3>Step 4: Generate OAuth 2.0 Client IDs</h3>
<p>Go to <b>Google Auth Platform &rarr; Clients &rarr; Create Client</b> (or <i>APIs &amp; Services &rarr; Credentials &rarr; Create Credentials &rarr; OAuth client ID</i>) and create the following clients:</p>

<details open>
  <summary><b>A. Web Application Client ID (Required for Android <code>serverClientId</code> &amp; Web)</b></summary>
  <ul>
    <li><b>Application type:</b> Web application</li>
    <li><b>Name:</b> <code>Raseedo Web Client</code></li>
    <li><b>Authorized JavaScript origins (if running Flutter Web):</b> <code>http://localhost:8080</code> (or your local/production origin)</li>
    <li>Click <b>Create</b> and copy the generated <b>Client ID</b> (ends with <code>.apps.googleusercontent.com</code>).</li>
  </ul>
</details>

<details open>
  <summary><b>B. Android Client ID (Required for Android APK / Play Store)</b></summary>
  <ul>
    <li><b>Application type:</b> Android</li>
    <li><b>Package name:</b> <code>com.example.billing_app</code> (must match <code>applicationId</code> in <code>android/app/build.gradle.kts</code>)</li>
    <li><b>SHA-1 certificate fingerprint:</b> Get your debug/release SHA-1 using one of the commands below:</li>
  </ul>
  <pre><code># Linux / macOS (Debug Keystore)
keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android

# Windows (Debug Keystore)
keytool -list -v -keystore "%USERPROFILE%\.android\debug.keystore" -alias androiddebugkey -storepass android -keypass android

# Or via Gradle inside the android/ folder
cd android &amp;&amp; ./gradlew signingReport</code></pre>
  <ul>
    <li>Paste the <b>SHA-1</b> value into Google Cloud Console and click <b>Create</b>.</li>
  </ul>
</details>

<details>
  <summary><b>C. Desktop Client ID (Optional — for Linux / Windows / macOS)</b></summary>
  <ul>
    <li><b>Application type:</b> Desktop app</li>
    <li><b>Name:</b> <code>Raseedo Desktop Client</code></li>
    <li>Click <b>Create</b> and copy the generated <b>Client ID</b>.</li>
  </ul>
</details>

<h3>Step 5: Where to Put Your Generated Keys in the Project</h3>

<table>
  <thead>
    <tr>
      <th align="left">File Path</th>
      <th align="left">Key / Placeholder to Replace</th>
      <th align="left">What to Paste</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td><code>lib/constants.dart</code></td>
      <td><code>kGoogleWebClientId</code></td>
      <td>Your <b>Web Application</b> Client ID (<code>xxxx.apps.googleusercontent.com</code>)</td>
    </tr>
    <tr>
      <td><code>lib/constants.dart</code></td>
      <td><code>kGoogleDesktopClientId</code></td>
      <td>Your <b>Desktop</b> Client ID (optional, for desktop builds)</td>
    </tr>
    <tr>
      <td><code>web/index.html</code></td>
      <td><code>&lt;meta name="google-signin-client-id" content="..."&gt;</code></td>
      <td>Your <b>Web Application</b> Client ID (required for Flutter Web)</td>
    </tr>
    <tr>
      <td><code>android/app/google-services.json</code></td>
      <td>Copy <code>android/app/google-services.json.example</code> &rarr; <code>google-services.json</code></td>
      <td>Optional: Fill with your Project Number, Project ID, Android/Web Client IDs &amp; lowercase SHA-1 (already gitignored!)</td>
    </tr>
  </tbody>
</table>

<p>
  <b>Example snippet in <code>lib/constants.dart</code>:</b>
</p>

<pre><code>const String kGoogleWebClientId =
    'YOUR_GOOGLE_WEB_CLIENT_ID.apps.googleusercontent.com';

const String kGoogleDesktopClientId =
    'YOUR_GOOGLE_DESKTOP_CLIENT_ID.apps.googleusercontent.com';</code></pre>

<hr />

<h2 id="-getting-started">🚀 Getting Started</h2>

<h3>Prerequisites</h3>
<ul>
  <li><b>Flutter SDK</b> (compatible with Dart SDK <code>^3.11.0</code>)</li>
  <li><b>Android Studio / Xcode / Chrome / Linux Toolchain</b> depending on target platform</li>
  <li><b>Bluetooth ESC/POS Thermal Printer</b> (optional — 58mm or 80mm for live receipt printing)</li>
</ul>

<h3>Installation &amp; Run</h3>

<pre><code># 1. Clone the repository
git clone &lt;your-repo-url&gt;
cd Raseedo_Linux_v10

# 2. Install Flutter dependencies
flutter pub get

# 3. (Optional) Add your Google Cloud OAuth Client IDs in lib/constants.dart &amp; web/index.html

# 4. Run on your connected device or emulator
flutter run

# 5. Build a release APK for Android
flutter build apk --release</code></pre>

<hr />

<h2 id="-project-architecture">🗂️ Project Architecture</h2>

<p>
  The codebase contains <b>45 Dart modules (~27,300+ LOC)</b> organized cleanly by responsibility:
</p>

<pre><code>lib/
├── main.dart                     # App bootstrap, providers &amp; theme setup
├── constants.dart                # Global shop defaults &amp; OAuth Client ID placeholders
├── models/                       # Data models (bill.dart, order_item.dart, product.dart)
├── providers/                    # State management (auth, billing, products, shop_settings, theme, cloud_restore)
├── screens/                      # 19 UI screens (Home, Bill, Invoice, Dashboard, History, Pending, Products, Backup, Settings, Guide, etc.)
├── services/                     # Core services (SQLite DB, ESC/POS Printer, Receipt &amp; PDF Builders, Drive Sync, WhatsApp, Image Search)
├── utils/                        # Responsive layout helpers
└── widgets/                      # Reusable UI components (product_card, order_item_card, price_entry_dialog)</code></pre>

<hr />

<h2 id="-tech-stack">🛠️ Tech Stack</h2>

<table>
  <thead>
    <tr>
      <th align="left">Category</th>
      <th align="left">Packages &amp; Technologies</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td><b>Framework &amp; UI</b></td>
      <td>Flutter, Dart <code>^3.11.0</code>, Provider (<code>provider</code>), <code>dynamic_color</code>, <code>material_ui</code></td>
    </tr>
    <tr>
      <td><b>Local Database</b></td>
      <td>SQLite (<code>sqflite</code>, <code>sqflite_common_ffi</code>, <code>path_provider</code>)</td>
    </tr>
    <tr>
      <td><b>Printing &amp; PDF</b></td>
      <td><code>print_bluetooth_thermal</code>, <code>esc_pos_utils_plus</code>, <code>pdf</code>, <code>printing</code>, <code>qr</code></td>
    </tr>
    <tr>
      <td><b>Cloud Backup &amp; Auth</b></td>
      <td><code>google_sign_in</code>, <code>google_sign_in_web</code>, <code>googleapis</code> (Drive API v3), <code>extension_google_sign_in_as_googleapis_auth</code></td>
    </tr>
    <tr>
      <td><b>Utilities &amp; Sharing</b></td>
      <td><code>share_plus</code>, <code>url_launcher</code>, <code>file_picker</code>, <code>image_picker</code>, <code>flutter_contacts</code>, <code>permission_handler</code>, <code>http</code>, <code>intl</code>, <code>uuid</code></td>
    </tr>
  </tbody>
</table>

<hr />

<h2>🔒 Security &amp; Git Hygiene</h2>

<ul>
  <li><code>.gitignore</code> rules are configured across the root, <code>android/</code>, <code>ios/</code>, <code>macos/</code>, and <code>web/</code> directories to block <code>google-services.json</code>, <code>GoogleService-Info.plist</code>, <code>.env</code> files, <code>key.properties</code>, <code>*.keystore</code> / <code>*.jks</code>, local <code>*.db</code> files, and build outputs.</li>
  <li><b>Never commit</b> your personal OAuth Client IDs, signing keystores, or production databases to a public repository.</li>
</ul>

<div align="center">
  <br />
  <sub>Built with ❤️ using Flutter &amp; SQLite — <b>Raseedo: Cash Memo &amp; POS Print</b></sub>
</div>
