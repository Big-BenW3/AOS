# Native Capabilities and the Permission Model

Every device capability you add carries three obligations, and they arrive together or not at all:

> **Every capability is a permission the user must grant, a review-policy risk the store will evaluate, and a privacy obligation you must be able to state.**

A permission prompt with no context is a denial. A background location permission with no purpose is a rejection. A stored identifier with no retention policy is a privacy violation. This reference covers what to reach for, how to ask, and what each capability costs.

## 1. The permission model

The flow is not "ask, then use." It is:

1. **Justify in the UI first.** A screen explaining why the capability is needed, with the action that requires it.
2. **Ask in context**, at the moment of use â€” never at launch, never grouped into a wall of prompts.
3. **Handle every outcome:** granted, denied this time, denied permanently (Android's `never_ask_again`, iOS's "Don't Allow"), and revoked after the grant.
4. **Provide a designed fallback.** The feature degrades to something usable; it does not become a dead end.
5. **Provide a route back.** `openSettings()` when the OS will not re-prompt.

```tsx
// React Native: ask in context, handle the four outcomes, and give a way back.
import { PermissionsAndroid, Linking } from 'react-native';

async function requestCamera() {
  const status = await PermissionsAndroid.request(
    PermissionsAndroid.PERMISSIONS.CAMERA,
    {
      title: 'Camera access',
      message: 'Field Notes uses the camera to photograph site conditions.',
      buttonPositive: 'Allow',
      buttonNegative: 'Not now',
    },
  );

  switch (status) {
    case 'granted':
      return 'granted';
    case 'denied':
      return 'denied';            // ask again later, in the same context
    case 'never_ask_again':
      return 'blocked';           // the OS will not re-prompt: route to Settings
    default:
      return 'unavailable';       // no camera on this device
  }
}
```

```ts
// Expo: the same discipline with a different API.
import * as Location from 'expo-location';

const { status, canAskAgain } = await Location.requestForegroundPermissionsAsync();
if (status !== 'granted' && !canAskAgain) {
  await Linking.openSettings();       // the only remaining path
}
```

Never prompt on cold start for a capability the user has not yet reached. Never prompt for a second permission until the first has been answered.

## 2. Camera

| Consideration | Rule |
|---|---|
| Library | `expo-camera` / `react-native-vision-camera` (the latter when you need frame-level control or a fast preview) |
| Permission | `CAMERA` (Android), `NSCameraUsageDescription` (iOS) |
| Denied state | A designed state explaining the feature and offering Settings |
| Output | Never write the full-resolution original into your application support directory by default; control retention |
| Review risk | A camera without an obvious purpose is a rejection. State the purpose in the usage string |

The usage string is user-facing and store-visible. "The app needs camera access" is not a purpose; "Photograph site conditions attached to a visit" is.

## 3. Location â€” the highest-risk capability

Location is the permission most likely to be rejected at review, most likely to be revoked, and most likely to be abused.

| Mode | Android | iOS | Notes |
|---|---|---|---|
| **Foreground, coarse** | `ACCESS_COARSE_LOCATION` | `NSLocationWhenInUseUsageDescription` + "Precise: Off" | The correct default. Ask only for precise when a concrete feature needs it. |
| **Foreground, precise** | `ACCESS_FINE_LOCATION` | `NSLocationWhenInUseUsageDescription` + precise | Requires a purpose a coarse location cannot serve |
| **Background** | `ACCESS_BACKGROUND_LOCATION` | `NSLocationAlwaysAndWhenInUseUsageDescription` | **A separate permission, a separate prompt, and a review gate.** Google Play and Apple both scrutinise it. |
| **One-time (iOS)** | â€” | "Allow Once" | Introduced to reduce abuse; treat it as the common case and design for it |

Rules:

- **Default to coarse.** Request precise location only in response to a user action that genuinely needs it, and let the user choose (iOS exposes a precise/approximate toggle in Settings).
- **Background location is a Level 3 privacy trade-off** (`RULEBOOK/CORE.md` Â§4.2). It is not an implementation detail. It requires the Owner's approval and a stated retention and deletion policy.
- **Use significant-change or geofencing, not continuous updates,** wherever the requirement allows. Continuous foreground tracking is the single largest battery cost available to you.
- **Show when location is in use.** iOS shows a blue bar and a status-bar indicator; a user who sees location active without understanding why will revoke it and leave a one-star review.

```ts
// Prefer the cheapest mode that satisfies the requirement.
const jobs = await Location.getCurrentPositionAsync({
  accuracy: Location.Accuracy.Balanced,      // not Highest
});
```

## 4. Notifications

- **Ask in context, after the user has a reason.** "Notify me when this job changes" is a context; launch is not.
- **Android 13+ requires a runtime permission** (`POST_NOTIFICATIONS`). iOS requires `UNUserNotificationCenter.requestAuthorization`. Both must be handled when denied.
- **Notification channels (Android) are a design decision.** Group them by what a user would want to mute.
- **Silent push / data messages** are not a notification and do not require the permission â€” but they still cost battery and network, and they still need a purpose.
- **Never use notifications as a retention mechanism.** The store review will read your copy.

## 5. Biometrics

Use biometrics to unlock locally-stored material â€” a cached session, a note, a payment confirmation. Biometrics are an **authentication convenience, not an authorization boundary**: the server re-authorizes anything sensitive.

```ts
// Expo: the fallback path is mandatory, not optional.
import * as LocalAuthentication from 'expo-local-authentication';

const result = await LocalAuthentication.authenticateAsync({
  promptMessage: 'Confirm to view saved invoices',
  fallbackLabel: 'Use device passcode',
  disableDeviceFallback: false,      // never lock the user out with no fallback
});
```

- **Never set `disableDeviceFallback: true`** without a stated reason and a recovery path.
- **A failed biometric must not delete the protected data.** Lock it; do not destroy it.
- **Biometric availability is device- and enrolment-dependent.** Check `hasHardwareAsync` and `isEnrolledAsync` and design for `false`.

## 6. Secure storage

**`AsyncStorage` and MMKV are not secure storage.** They are plaintext files in the app sandbox. On a rooted or jailbroken device, and to anything running as the same user, they are readable.

| Platform | The secure option | Backed by |
|---|---|---|
| iOS | Keychain (`kSecClassGenericPassword`), via `expo-secure-store` / `react-native-keychain` | The Secure Enclave; survives app reinstall unless configured otherwise |
| Android | Keystore-backed `EncryptedSharedPreferences` or the KeyStore, via the same libraries | A hardware-backed keystore where available |

Rules:

- **Store the refresh token and the session credential there.** Store nothing that is not a credential in there â€” a secure store is slower and small.
- **Set the access control.** iOS `biometryCurrentSet` / `whenPasscodeSetThisDeviceOnly` prevents the item moving to a new device.
- **A Root/Jailbreak detection decision is a threat-model decision,** not a checkbox. It has false positives and it breaks legitimate users. State the threat model first (`RULEBOOK/SECURITY.md` Â§2).
- **Never store the API key of a third-party service in the app at all.** It ships in the binary and is public. Route it through your server (`RULEBOOK/SECURITY.md` Â§7).

## 7. Contacts, calendar, and media

- **Read-only by default.** Request read access; request write access only for a feature that writes, and only when the user initiates it.
- **Contacts contain third-party personal data.** Do not upload them, hash them for matching, or include them in logs without an explicit decision and a privacy disclosure (`RULEBOOK/SECURITY.md` Â§11).
- **Photo-library access has granularity on both platforms** â€” a limited-selection picker (iOS `PHPicker`, Android's photo picker) avoids the full-library permission entirely and is the right default.
- **The task is usually "pick one item," not "read the library."** Use the system picker.

## 8. Background execution

| Platform | Mechanism | Constraint |
|---|---|---|
| iOS | `BGTaskScheduler`, `Background fetch`, silent push | The OS decides *when*; minutes to hours, and never on a schedule you control |
| Android | `WorkManager`, `ForegroundService` | A foreground service shows a persistent notification; battery-optimisation exemptions are scrutinised at review |
| Cross-platform | `expo-task-manager` + `expo-background-fetch` | The OS still decides |

Rules:

- **Background work must be short, bounded, and cancellable,** and it must survive being killed mid-task without corrupting data (`offline-first.md` Â§5).
- **A foreground service requires a notification the user can see.** That is the platform's design, not a nuisance.
- **Battery-optimisation exemption is a review risk** and a trust cost. Do not request it as a default.

## 9. Deep links, share sheets, haptics, and sensors

- **Deep links** are an input surface. Validate every parameter; never let a URL drive an authorization decision or an open redirect. Full detail in `navigation.md` Â§4.
- **Share sheets** (`Share.share()`, `UIActivityViewController`, `Intent.createChooser`) are the correct way to move content out of your app â€” not a custom email composer, and not a silent background upload.
- **Haptics** are feedback, not decoration. One per confirmed action; never on a scroll, a drag, or a repeating event. Respect the system setting and the reduced-motion preference.
- **Sensors** (accelerometer, gyroscope, barometer, step counter) drain battery continuously. Register for the lowest rate that satisfies the requirement and unregister when the screen is not visible.

## 10. Platform differences to design for

| Concern | iOS | Android |
|---|---|---|
| Permission prompt | Once, then Settings | Twice, then `never_ask_again`, then Settings |
| Location precision | User-selectable precise/approximate per app | Coarse and fine are separate permissions |
| Photo access | Limited library selection | Photo picker (no permission needed) |
| Background work | `BGTaskScheduler`, unpredictable | `WorkManager`, foreground services visible |
| Privacy declarations | Privacy manifest (`PrivacyInfo.xcprivacy`) with declared data types and required-reason APIs | Play Data safety form |
| Deep links | Universal Links (verified) / custom scheme | App Links (verified, `autoVerify`) / custom scheme |

**Both platforms now require a privacy declaration.** The iOS privacy manifest and the Play Data safety form are deliverables, not paperwork: every collected data type and every required-reason API category must be declared, and the declaration must match the code. A mismatch is a review rejection and, after release, a removal.

## 11. Failure modes

- **A wall of permission prompts on cold launch,** before the user has reached any of the features.
- **A background-location permission requested with no purpose** and rejected at review.
- **The denied state designed as an error,** so a user who declines is stuck.
- **No route to Settings** after a permanent denial.
- **A refresh token in `AsyncStorage`.**
- **A third-party API key bundled in the app,** because "it is obfuscated."
- **Contacts uploaded for matching** without a decision and a disclosure.
- **Continuous foreground location** where a significant-change subscription would serve.
- **`disableDeviceFallback: true`** on biometrics with no recovery path.
- **Haptics on every scroll,** ignoring the system setting.
- **A privacy declaration that does not match the code.**
- **A capability added "while we are here"** with no screen using it, so the permission is unexplained.