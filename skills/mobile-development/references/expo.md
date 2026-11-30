# Expo and EAS

This reference owns Expo's managed/bare spectrum, `expo-router`, config plugins, EAS Build and Submit, OTA updates, and the SDK upgrade path. It assumes `references/react-native.md` for React Native itself and `references/navigation.md` for navigation patterns.

**Reference source:** Expo https://expo.dev/ · Docs https://docs.expo.dev/

**Version discipline.** Expo ships as an SDK whose packages are version-aligned as a set: the Expo SDK, React Native, and the Expo modules are released together and are only guaranteed compatible at the matching versions. Every name in this file is stable in a current SDK, but verify against the installed SDK before relying on a flag or a field (`RULEBOOK/CORE.md` §6, non-negotiable 2).

## 1. The managed/bare spectrum

"Managed" and "bare" are not two products. They are two ends of a dial.

| Mode | What it means | When it is right |
|---|---|---|
| **Managed (Expo Go)** | No native project in the repo; Expo Go (a prebuilt sandbox app) provides the native modules from the Expo SDK | Learning, prototyping, and demos. **Never a production release.** |
| **Managed with a dev build** | You still own no native project, but you build your own debug binary with `expo-dev-client` that includes your native dependencies | Day-to-day development with any native library |
| **Continuous Native Generation (CNG)** | `expo prebuild` generates `ios/` and `android/` from `app.config.ts` on demand; the folders are gitignored | Teams that want zero native merge conflicts |
| **Bare workflow** | You commit and own `ios/` and `android/` and edit them directly | Deep native customisation, or a project that predates CNG |

```json
// app.json — the declarative native configuration.
// (Comments are not valid JSON; the equivalent app.config.ts follows in §3.)
{
  "expo": {
    "name": "Field Notes",
    "slug": "field-notes",
    "scheme": "fieldnotes",
    "orientation": "portrait",
    "userInterfaceStyle": "automatic",
    "ios": {
      "bundleIdentifier": "com.example.fieldnotes",
      "supportsTablet": true,
      "infoPlist": {
        "NSLocationWhenInUseUsageDescription": "Show nearby jobs on the map."
      }
    },
    "android": {
      "package": "com.example.fieldnotes",
      "permissions": ["ACCESS_COARSE_LOCATION"]
    },
    "plugins": ["expo-router", "expo-location", "expo-secure-store"],
    "extra": { "apiBaseUrl": "https://api.example.com" }
  }
}
```

The rule: **start managed and escape downward only when you have a specific native requirement.** Escaping upward is expensive and rarely possible. `app.config.ts` over `app.json` when you need environment-dependent values, because a JS config file can read `process.env`.

## 2. `expo-router`

`expo-router` is a React Navigation-based, file-system router. The `app/` directory is the route table.

```tsx
// app/_layout.tsx — the root navigator; every route inherits it.
import { Stack } from 'expo-router';

export default function RootLayout() {
  return (
    <Stack screenOptions={{ headerShown: false }}>
      <Stack.Screen name="(tabs)" />
      <Stack.Screen name="order/[id]" options={{ presentation: 'card' }} />
      <Stack.Screen name="compose" options={{ presentation: 'modal' }} />
    </Stack>
  );
}

// app/(tabs)/_layout.tsx — a tab navigator nested in the stack.
import { Tabs } from 'expo-router';

export default function TabsLayout() {
  return (
    <Tabs screenOptions={{ headerShown: false }}>
      <Tabs.Screen name="index" options={{ title: 'Jobs' }} />
      <Tabs.Screen name="profile" options={{ title: 'Profile' }} />
    </Tabs>
  );
}
```

```tsx
// app/order/[id].tsx — a typed dynamic route.
import { useLocalSearchParams, Stack } from 'expo-router';

export default function OrderScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  return (
    <>
      <Stack.Screen options={{ title: `Order ${id}` }} />
      <OrderDetail orderId={id} />
    </>
  );
}
```

Rules:

- **The route is the single source of truth for what is on screen.** Do not mirror route params into component state (`navigation.md` §4; `skills/frontend/references/state-management.md` §3.2).
- **Use `useRouter()` for imperative moves, `<Link>` for declarative ones.** Both must carry typed params, not string interpolation of an object.
- **`+not-found.tsx` is required.** Any unmatched deep link must land somewhere designed.
- **Typed routes are experimental in some SDK versions** — verify the flag (for example `experiments.typedRoutes`) against your installed SDK before relying on generated types.

## 3. Config plugins and native escape hatches

A config plugin is a function that edits the generated native project during `expo prebuild`. It is how you reach a native configuration without maintaining an Xcode project.

```ts
// app.config.ts — environment-aware, and passing options to Expo modules.
export default ({ config }) => ({
  expo: {
    ...config,
    plugins: [
      'expo-router',
      'expo-secure-store',
      [
        'expo-location',
        {
          locationAlwaysAndWhenInUsePermission:
            'Record which site each visit belongs to.',
          isAndroidBackgroundLocationEnabled: true,
        },
      ],
      './plugins/withDeepLinkScheme',
    ],
    extra: {
      apiBaseUrl: process.env.API_BASE_URL ?? 'https://api.example.com',
    },
  },
});
```

```ts
// plugins/withDeepLinkScheme.ts — a local plugin for behaviour no module exposes.
import { withAndroidManifest } from 'expo/config-plugins';
import type { ConfigPlugin } from '@expo/config-plugins';

const SCHEME = 'fieldnotes';

const withDeepLinkScheme: ConfigPlugin = (config) =>
  withAndroidManifest(config, (cfg) => {
    const app = cfg.modResults.manifest.application?.[0];
    const main = app?.activity?.find(
      (a) => a.$?.['android:name'] === '.MainActivity',
    );
    main?.intentFilter?.push({
      $: { 'android:autoVerify': 'false' },
      action: [{ $: { 'android:name': 'android.intent.action.VIEW' } }],
      data: [{ $: { 'android:scheme': SCHEME } }],
      category: [
        { $: { 'android:name': 'android.intent.category.DEFAULT' } },
        { $: { 'android:name': 'android.intent.category.BROWSABLE' } },
      ],
    });
    return cfg;
  });

export default withDeepLinkScheme;
```

Guidance:

- **Prefer a maintained Expo module over a hand-written plugin.** A plugin is native code you now own.
- **A plugin that adds a background permission, an exported component, or a cleartext exception is a security change** and gets the review in `RULEBOOK/SECURITY.md` §15.
- **Never disable Android's cleartext restriction** (`usesCleartextTraffic`) to make a development URL work.
- **When a library has no Expo module**, check whether it needs native code at all. If it does, add the config plugin or drop to a dev build — and if it needs source-level native edits, the bare workflow is the honest answer.

## 4. EAS Build, Submit, and Update

```json
// eas.json
{
  "cli": { "version": ">= 10.0.0", "appVersionSource": "remote" },
  "build": {
    "development": { "developmentClient": true, "distribution": "internal", "channel": "development" },
    "preview":     { "distribution": "internal", "channel": "preview" },
    "production":  { "autoIncrement": true, "channel": "production" }
  },
  "submit": { "production": {} }
}
```

- **Development profile** — a debug build with your native dependencies; pairs with `expo-dev-client` and Metro.
- **Preview profile** — a release-signed internal build for QA, without store submission.
- **Production profile** — the store artifact, with `autoIncrement` managing `buildNumber`/`versionCode` remotely.

```bash
eas build --profile development --platform ios     # dev client build
eas build --profile production  --platform all     # store artifacts
eas submit --platform ios --latest                 # App Store / Play upload
```

Submit requires store credentials you have deliberately granted: an App Store Connect API key for iOS, a Play service-account JSON key for Android. Those credentials belong in EAS secret storage, never in the repo (`RULEBOOK/SECURITY.md` §7).

## 5. Development builds versus Expo Go

| | Expo Go | Development build |
|---|---|---|
| Native modules | Only the modules bundled in the Expo Go app | Every dependency in your `package.json` |
| Custom native code | No | Yes |
| Matches production | No | Yes |
| Use for | Prototyping, learning, quick demos | All real development |

**Never develop on Expo Go and discover at release time that the app does not run.** Any project with a custom native module, a non-SDK library, or a production target uses a development build. Expo Go is a sandbox; the mismatch between the sandbox and your binary is the failure.

## 6. OTA updates and their review-policy risk

EAS Update ships JavaScript and assets to installed apps without a store review, via `expo-updates`.

```bash
eas update --branch production --message "Fix order list crash"
```

The benefits are real: a crash fix reaches users in minutes instead of days.

The risks are equally real:

- **Store policy risk.** iOS permits updates that deliver interpreted code in limited circumstances; the update must not change the app's primary purpose, add capabilities the binary does not have, or circumvent review. Google Play expects the update facility to be disclosed and behaves similarly. A JS update that turns a note-taking app into something else is a rejection and a removal.
- **Operational risk.** A bad OTA reaches 100% of users instantly, with no review gate. That is a release process that must have a rollback (`eas update --branch` pointed back at a known-good branch, or `Updates.reloadAsync()` deferring) and a canary (a percentage rollout, or an internal channel first).
- **Version-skew risk.** An OTA can only change JS and assets. If the update assumes a native capability the installed binary lacks, it crashes on old installs. Use `runtimeVersion` policy tied to the native build (`"runtimeVersion": { "policy": "appVersion" }`) so the OTA targets compatible binaries.

Treat every OTA as a production deployment (`skills/devops-infrastructure/references/deployment.md`), not as a convenience.

## 7. The SDK upgrade path

```bash
npx expo install expo@^<sdk> --fix      # align every Expo package to the SDK
npx expo-doctor                          # surface version mismatches
eas build --profile production --platform all   # rebuild both binaries
```

- **`expo install --fix` is the only supported way to align versions.** Hand-editing versions against the SDK table is how projects end up with an incompatible tree.
- **The React Native version is pinned by the SDK.** Do not upgrade React Native independently of Expo.
- **An SDK upgrade is a native change**, so it requires a new binary and a store submission — the OTA cannot carry it.
- **Upgrade one SDK at a time**, run the test suite, and commit. Two SDKs in one diff is how a regression hides.

## 8. Trade-offs

| Expo buys you | Expo costs you |
|---|---|
| No local Xcode/Android Studio required for the common path | Another dependency between you and the native toolchain |
| Fast iteration, fast internal builds | Version alignment constraints; a package outside the SDK table is friction |
| Declarative native configuration in reviewable JS | Config-plugin work for anything non-standard |
| OTA delivery for JS and asset fixes | Release-policy exposure and a mandatory rollback path |
| EAS Build removes machine-specific builds | Build minutes, and credentials now live in EAS |

**The honest summary:** Expo removes the native toolchain from the critical path and adds a versioned abstraction over it. That trade is correct for the majority of apps. It is wrong for an app whose primary difficulty is native.

## 9. Failure modes

- **Developing on Expo Go** and discovering at release that the production build lacks a module.
- **A secret in `app.config.ts` committed to the repo**, or in `extra` where it ships in the bundle (`RULEBOOK/SECURITY.md` §7).
- **Hand-editing dependency versions** instead of `expo install --fix`.
- **Upgrading React Native independently of the Expo SDK.**
- **An OTA update that changes the app's purpose** or assumes a native capability the binary lacks.
- **An OTA release with no rollback path and no canary.**
- **A config plugin that silences a platform security restriction** (cleartext traffic, exported components, background permissions) to make a development URL work.
- **A local plugin written for behaviour a maintained Expo module already provides.**
- **Route params interpolated as strings** rather than typed route params (`navigation.md` §4).
- **`app.json` where `app.config.ts` was needed**, so environment-dependent configuration is baked into the artifact.