# Adrafinil on macOS 15 (Sequoia) — backport notes

Upstream [kageroumado/adrafinil](https://github.com/kageroumado/adrafinil) targets **macOS 26.4**.
This fork carries a small patch set that lowers the deployment target to **macOS 15.4**, so the app
runs on Sequoia (15.4–15.7) as well as Tahoe. This file documents what the patch set changes, how
to build on a Sequoia machine, and how to re-apply the patches when upstream updates.

> **This fork is source-only — there is no DMG.** A signed, notarized DMG requires a paid Apple
> Developer account, and without one the privileged helper won't install for anyone but the person
> who built it. So there is nothing to download: [build it yourself](#building-for-macos-15). The
> in-app updater's *installer* is pointed at this fork's (empty) releases so it can never swap a
> Sequoia build for one of upstream's macOS-26-only DMGs; the *version check* stays on upstream, so
> you still learn when a new upstream version ships and can rebuild from source. (See patch 8.)

To see the patch set itself: `git log upstream/main..main` (after adding the `upstream` remote, below).

## What the patch set changes

1. **Project file** — `Adrafinil.xcodeproj/project.pbxproj`, three values:
   - `MACOSX_DEPLOYMENT_TARGET`: `26.4` → `15.4`. Set once at the project level (Debug + Release);
     no target overrides it.
   - `objectVersion`: `100` → `77`. Format 100 is written by Xcode 26.4, which only runs on
     macOS 26 — so Xcode 26.0–26.3, the newest Xcode that runs on Sequoia, refuses to open the
     project at all ("future Xcode project file format"). Format 77 supports everything the project
     uses, including filesystem-synchronized groups.
   - `preferredProjectObjectVersion`: `100` → `77`. A hint Xcode 26.4 records next to
     `objectVersion`; left at 100 it nudges Xcode 26.3 to "update" the project back to format 100
     (undoing the line above), so it has to track `objectVersion`.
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
6. **Vendored updater dependency** — `AdrafinilUpdater/` (a new fork-only local Swift package).
   v1.6.0's silent updater (`Adrafinil/App/SilentUpdates.swift`) uses Tiptoe's `TiptoeGitHub`, whose
   whole implementation sits behind the `#if GitHubSupport` **SwiftPM package trait**. Xcode 26.0–26.3
   does not honor package traits at build time — it neither defines the trait's compilation condition
   nor links the trait-gated `AppUpdater` dependency — so consumed as a plain remote package,
   `import TiptoeGitHub` compiles to an empty module ("cannot find type 'TiptoeGitHub'"). Upstream
   turns the trait on with a `traits` key in the project file, which Xcode 26.4 honors and 26.3
   silently ignores. `AdrafinilUpdater` closes the gap: it vendors Tiptoe 1.0.0's `Tiptoe` +
   `TiptoeGitHub` sources verbatim and enables `GitHubSupport` the one way Xcode 26.3 respects — a
   `.define("GitHubSupport")` in the target's `swiftSettings` — linking `AppUpdater` unconditionally.
   The app depends on this package's `Tiptoe` / `TiptoeGitHub` products instead of a remote Tiptoe
   reference, so `SilentUpdates.swift` stays byte-identical to upstream. See
   `AdrafinilUpdater/Package.swift`.
7. **Lint excludes** — `.swiftformat` and `.swiftlint.yml` exclude `AdrafinilUpdater/`, whose sources
   are verbatim upstream Tiptoe and not ours to reformat.
8. **Updater target split** — `Adrafinil/App/SilentUpdates.swift`. Since this fork ships no DMGs, the
   in-place *installer* (`TiptoeGitHub`) is repointed from `owner`/`repo` to new
   `installOwner`/`installRepo` = `valentine`/`adrafinil` — an empty release feed, so it downloads
   nothing and can never pull upstream's macOS-26-only DMGs onto a Sequoia machine. The notify-only
   *version check* (`UpdateCheckService`, which already hardcodes upstream) and the "what's new"
   release notes / links (`WhatsNewView`, via `owner`/`repo`) stay on upstream, so users still learn
   when a new upstream version ships. `README.md`'s Download section is rewritten to say so.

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
| `Adrafinil.xcodeproj/project.pbxproj` | Take upstream's version of everything, then re-assert the three backport values: `objectVersion = 77;`, `preferredProjectObjectVersion = 77;`, and `MACOSX_DEPLOYMENT_TARGET = 15.4;` (2 occurrences). Also keep the app target's package product dependencies pointing at the local `AdrafinilUpdater` package (`Tiptoe` + `TiptoeGitHub` products) rather than a remote Tiptoe reference. If upstream bumped the format again, 77 keeps working as long as the project sticks to features it supports — the build will tell you. |
| `AdrafinilUpdater/` (fork-only) | Not in upstream, so it never conflicts. If upstream bumps its Tiptoe dependency, re-vendor: copy the new tag's `Sources/Tiptoe/` and `Sources/TiptoeGitHub/` over this package's (verbatim), then update the `AppUpdater` lower bound in `AdrafinilUpdater/Package.swift` to match Tiptoe's. |
| `SilentUpdates.swift` | Take upstream's version, then re-apply patch 8: add `installOwner`/`installRepo` = `valentine`/`adrafinil` and point the two `TiptoeGitHub(owner:repo:)` constructions at them (leave `owner`/`repo` on upstream for the version check + notes). |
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

If a dependency turns up as an **empty module** ("cannot find type …") rather than an availability
error, upstream gated it behind a **SwiftPM package trait** — Xcode 26.3 doesn't honor traits at
build time. Vendor the trait-gated target the way `AdrafinilUpdater` does (verbatim sources + the
trait as a `swiftSettings` `.define` + its conditional dependencies made unconditional).

### Verify before pushing

1. `xcodebuild … build` (command above) — compiles all four products.
2. `swift test --package-path AdrafinilShared` — unit tests.
3. `otool -l … | grep -A4 LC_BUILD_VERSION` — `minos 15.4`.
4. Launch the app on a Sequoia machine and eyeball the material-fallback UI (popover, installer,
   settings) — the compiler can't judge the visuals.
