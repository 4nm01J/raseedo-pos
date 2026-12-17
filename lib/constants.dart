/// Yeh file poore app ke global constants store karti hai jo services aur screens me use hote hain.
/// Kya karta hai: Shop details (naam, address, phone number) aur Google OAuth Client IDs ek jagah define karta hai.
/// Kaise kaam karta hai: `const` compile-time constants provide karta hai taaki memory extra use na ho aur har screen/PDF me same data jaye.
/// Core Logic: Agar shop ka naam ya mobile number change karna ho, toh sirf yahan update karne se Invoice, PDF, aur Receipt sab jagah automatically update ho jata hai.
library;

// ---- Google OAuth Configuration (Google Cloud Console — Replace with your own OAuth Client IDs) ----
// Kya karta hai: Google Sign-In aur Google Drive backup ke liye Web Client ID store karta hai.
// Kaise kaam karta hai: `GoogleSignInService.initialize()` is constant ko read karke OAuth token request karta hai.
// Core Logic: Android aur Web dono par Google authentication ko your Google Cloud project se link karne ke liye yeh exact Web Client ID zaroori hai.
const String kGoogleWebClientId =
    'YOUR_GOOGLE_WEB_CLIENT_ID.apps.googleusercontent.com';

const String kGoogleDesktopClientId =
    'YOUR_GOOGLE_DESKTOP_CLIENT_ID.apps.googleusercontent.com';

// Reference Details (Google Cloud Console me configured Android OAuth Client ki jankari):
// Package Name: com.example.billing_app
// SHA-1 Fingerprint: YOUR_APP_SHA1_FINGERPRINT
// Android Client ID: YOUR_ANDROID_CLIENT_ID.apps.googleusercontent.com

// ---- Shop Details Constants ----
// Kya karta hai: Shop ka official naam, full address aur contact number store karta hai.
// Kaise kaam karta hai: Yeh constants PDF builder, thermal receipt builder aur UI headers me directly import kiye jate hain.
// Core Logic: Single source of truth maintain karta hai taaki har bill aur receipt par shop ki sahi branding dikhe.
const String kShopName = 'Raseedo';
const String kShopAddress = 'Raseedo Main Road, Kolhapur';
const String kShopMobile = '+91-98601-00075';
