# Adrafinil on macOS 15 (Sequoia) — backport notes

Upstream [kageroumado/adrafinil](https://github.com/kageroumado/adrafinil) targets **macOS 26.4**.
This fork carries a small patch set that lowers the deployment target to **macOS 15.4**, so the app
runs on Sequoia (15.4–15.7) as well as Tahoe. This file documents what the patch set changes, how
to build on a Sequoia machine, and how to re-apply the patches when upstream updates.

To see the patch set itself: `git log upstream/main..main` (after adding the `upstream` remote, below).

## What the patch set changes

1. **Project file** — `Adrafinil.xcodeproj/project.pbxproj`, two values:
   - `MACOSX_DEPLOYMENT_TARGET`: `26.4` → `15.4`. Set once at the project level (Debug + Release);
     no target overrides it.
   - `objectVersion`: `100` → `77`. Format 100 is written by Xcode 26.4, which only runs on
     macOS 26 — so Xcode 26.0–26.3, the newest Xcode that runs on Sequoia, refuses to open the
     project at all ("future Xcode project file format"). Format 77 supports everything the project
     uses, including filesystem-synchronized groups.
2. **Adaptive Liquid Glass layer** — `Adrafinil/App/DesignSystem/GlassComponents.swift`. All
   macOS-26-only Liquid Glass API usage is gated behind `if #available(macOS 26.0, *)` in this one
   file:
   - `glassCard(cornerRadius:tint:)` — Liquid Glass on 26+; a `.regularMaterial` fill carrying the
     same tint, edged with a hairline stroke, below.
   - `GlassContainer` — wraps `GlassEffectContainer` on 26+; a plain passthrough below.
   - `.glassButtonStyle()` / `.glassProminentButtonStyle()` — `.buttonStyle(.glass)` /
     `.buttonStyle(.glassProminent)` on 26+; capsule `.bordered` / `.borderedProminent` below.
3. **Call sites** — `MenuPopover.swift`, `InstallerView.swift`, `CodexTrustView.swift` use the
   adaptive helpers instead of the raw macOS-26 APIs (mechanical substitutions, listed under
   [Patching](#patching-when-upstream-updates)).
4. **Info.plists** — `LSMinimumSystemVersion` `14.0` → `15.4` in `AdrafinilDaemon/Info.plist` and
   `AdrafinilHelper/Info.plist`, matching the real binary floor.
5. **Docs** — README badge and requirements, `Docs/ARCHITECTURE.md` build-settings section.

Nothing else needed changing. The whole system-services layer (IOPM assertions + `pmset`,
XPC/Mach services, the CLI Unix socket, `SMAppService` registration, `MenuBarExtra`, IOKit
monitors, notifications, chimes) uses macOS 13-and-earlier APIs and is untouched.

## Why the floor is 15.4

The daemon and app use `isolated deinit` (five sites: the daemon monitors, `EventLog`, and
`AppStatusModel`), a Swift feature that requires the **macOS 15.4** Swift runtime. Everything else
would tolerate lower:

| Target | What it would additionally take |
|--------|--------------------------------|
| 15.4–15.7 | Nothing — this patch set. |
| 15.0–15.3 | Refactor the five `isolated deinit` sites into explicit `stop()`/cleanup methods. |
| 14.x | Also remove/gate `@Previewable` in `#Preview` blocks (`SettingsView.swift`, `SpiralEye.swift`). |
| ≤13.x | Blocked by `@Observable` (macOS 14) — an `ObservableObject` rewrite; not worth it. |

## Building for macOS 15

**Running** the app needs macOS 15.4+. **Building** it still needs Xcode 26 (the macOS 26 SDK must
be present to compile the availability-gated Liquid Glass branches), and Xcode's own host
requirements decide where that's possible:

| Host macOS | Newest usable Xcode | Can build? |
|------------|--------------------|------------|
| 15.4–15.5 | Xcode 16.x | No — run-only. Xcode 26 needs 15.6+. |
| 15.6–15.7 | Xcode 26.0–26.3 | **Yes.** |
| 26.x | Any Xcode 26, incl. 26.4 | Yes — but see the warning below. |

Build exactly as upstream documents (see `README.md` → Building): open `Adrafinil.xcodeproj`,
select the **Adrafinil** scheme, set your development team, Run. Headless compile check and tests:

```sh
xcodebuild -project Adrafinil.xcodeproj -scheme Adrafinil -configuration Debug \
  -destination 'generic/platform=macOS' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build

swift test --package-path AdrafinilShared
```

To confirm a build's floor, check the load command on any product binary:

```sh
otool -l Adrafinil.app/Contents/MacOS/Adrafinil | grep -A4 LC_BUILD_VERSION   # expect: minos 15.4
```

> ⚠️ **Never install the `CODE_SIGNING_ALLOWED=NO` compile-check build.** Skipping codesign leaves
> the linker's fallback ad-hoc signatures, whose identifiers are `AdrafinilDaemon-<hex>` instead of
> `AdrafinilDaemon` — and `CallerVerifier` (by design) rejects those, so the helper refuses the
> daemon's XPC connections and nothing works. For a runnable unsigned build, use a **Release** build
> with a real ad-hoc codesign step and explicit identifiers:
>
> ```sh
> xcodebuild -project Adrafinil.xcodeproj -scheme Adrafinil -configuration Release \
>   -destination 'generic/platform=macOS' CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- build
> APP=~/Library/Developer/Xcode/DerivedData/Adrafinil-*/Build/Products/Release/Adrafinil.app
> codesign -f -s - -i AdrafinilDaemon --options runtime "$APP/Contents/Library/LaunchAgents/AdrafinilDaemon"
> codesign -f -s - -i AdrafinilHelper --options runtime "$APP/Contents/Library/LaunchDaemons/AdrafinilHelper"
> codesign -f -s - -i glass.kagerou.adrafinil.cli --options runtime "$APP/Contents/Helpers/adrafinil"
> codesign -f -s - --options runtime --preserve-metadata=identifier,entitlements "$APP"
> ```
>
> (Xcode preserves the linker identifiers on embedded tools even with `CODE_SIGN_IDENTITY=-`, hence
> the explicit re-sign. Debug builds also don't run from /Applications — the debug-dylib mechanism
> trips hardened-runtime library validation.) Two follow-ups when replacing an ad-hoc install:
> SMAppService registrations pin the exact ad-hoc cdhashes, so after swapping binaries the daemon
> fails to spawn (`EX_CONFIG` / Launch Constraint Violation) until you run **Repair** in the app's
> popover; and if you set `pmset disablesleep` manually, the helper will clear it — it owns that
> pref and resets it on respawn so a leaked block can't pin the Mac awake forever.

> ⚠️ **Do not let Xcode 26.4+ re-save the project file.** Opening the project in Xcode 26.4 (on a
> macOS 26 machine) and accepting any project-format upgrade rewrites `objectVersion` back to `100`,
> which locks Sequoia machines out again. If it happens, the fix is re-applying the one-line
> `objectVersion = 77;` change.

### Known console noise on Sequoia

When run from Xcode on macOS 15, the console may print:

```
Unable to open mach-O at path: /AppleInternal/Library/BuildRoots/…/RenderBox.framework/Versions/A/Resources/default.metallib  Error:2
```

This is a **harmless, well-known macOS Sequoia logging bug** in Apple's private RenderBox framework
(the renderer behind SwiftUI's Metal-backed effects, e.g. the material surfaces this backport uses).
The framework probes an Apple-internal build path that doesn't exist on customer systems (`Error:2`
= file not found) and falls back normally. It appears across unrelated SwiftUI apps on Sequoia and
does not indicate a problem with the app.

## Patching when upstream updates

One-time setup:

```sh
git remote add upstream https://github.com/kageroumado/adrafinil.git
```

Then, per upstream release:

```sh
git fetch upstream
git merge upstream/main        # or: git rebase upstream/main (clean patch stack, but force-push)
```

### Conflict hotspots

| File | What to do |
|------|-----------|
| `Adrafinil.xcodeproj/project.pbxproj` | Take upstream's version of everything, then re-assert the two backport values: `objectVersion = 77;` and `MACOSX_DEPLOYMENT_TARGET = 15.4;` (2 occurrences). If upstream bumped the format again, 77 keeps working as long as the project sticks to features it supports — the build will tell you. |
| `GlassComponents.swift` | Keep the fork's adaptive version. If upstream changed `glassCard`'s glass branch, fold their change into the `#available(macOS 26.0, *)` branch only. |
| `MenuPopover.swift`, `InstallerView.swift`, `CodexTrustView.swift` | Take upstream's version, then re-run the substitutions below on the merged result. |
| `README.md`, `Docs/ARCHITECTURE.md`, the two Info.plists | Take upstream's version, re-apply the 15.4 wording/values. |

### Mechanical substitutions for new upstream UI code

Apply these anywhere upstream added raw glass API usage (any file, not just the three above):

| Upstream writes | Replace with |
|-----------------|--------------|
| `.buttonStyle(.glass)` | `.glassButtonStyle()` |
| `.buttonStyle(.glassProminent)` | `.glassProminentButtonStyle()` |
| `GlassEffectContainer(` | `GlassContainer(` |
| direct `glassEffect(...)` / `Glass` values | route through `glassCard(...)`, or add a new gated helper in `GlassComponents.swift` |

### Let the compiler find the rest

With the deployment target at 15.4, **any** unguarded macOS-26-only API upstream introduces becomes
a hard compile error ("only available in macOS 26.0 or newer") — nothing can slip through silently.
For each error, prefer adding a small gated helper next to the others in `GlassComponents.swift`
over inline `if #available` at call sites, so future merges stay mechanical.

If an error names a *Swift language/runtime* feature (like `isolated deinit`) rather than an API,
that's upstream raising the runtime floor — decide whether to refactor it out or raise the fork's
target.

### Verify before pushing

1. `xcodebuild … build` (command above) — compiles all four products.
2. `swift test --package-path AdrafinilShared` — unit tests.
3. `otool -l … | grep -A4 LC_BUILD_VERSION` — `minos 15.4`.
4. Launch the app on a Sequoia machine and eyeball the material-fallback UI (popover, installer,
   settings) — the compiler can't judge the visuals.
