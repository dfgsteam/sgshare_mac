# Repository Guidelines

## Project Structure & Module Organization
`sgshare_desktop/sgshare_desktop/` contains the macOS SwiftUI app, including screens such as `ComposeShareView.swift`, shared models and services like `ShareAppModel.swift`, and app configuration in `SharedConfig.swift`. `sgshare_desktop/sgshare_share_extension/` contains the Share Extension entry points and extension-specific model/support code. Tests live in `sgshare_desktop/sgshare_desktopTests/` for unit coverage and `sgshare_desktop/sgshare_desktopUITests/` for UI automation. Built products are emitted under `sgshare_desktop/Products/` and should not be edited manually.

## Build, Test, and Development Commands
Open the project in Xcode and use the `sgshare_desktop` app target for normal development. Common CLI commands:

```sh
xcodebuild -project sgshare_desktop/sgshare_desktop.xcodeproj -scheme sgshare_desktop -destination 'platform=macOS' build
xcodebuild -project sgshare_desktop/sgshare_desktop.xcodeproj -scheme sgshare_desktop -destination 'platform=macOS' test
xcodebuild -project sgshare_desktop/sgshare_desktop.xcodeproj -scheme sgshare_share_extension -destination 'platform=macOS' build
```

Use the first command to compile the app, the second to run unit and UI tests attached to the app scheme, and the third to validate the share extension target in isolation.

## Coding Style & Naming Conventions
Use Swift with 4-space indentation and standard Xcode formatting. Follow existing naming: `PascalCase` for types, `camelCase` for properties and methods, and clear SwiftUI view names ending in `View`. Prefer `@State private var` for local view state, `let` for immutable values, and `async`/`await` over Combine for new async work. Keep comments sparse and only for non-obvious logic.

## Testing Guidelines
Unit tests use Apple’s `Testing` framework with `@Test` functions in `sgshare_desktopTests.swift`. UI tests use `XCTest` in `sgshare_desktopUITests/`. Add focused tests for service logic, decoding, and state transitions when changing models or workflows. Name tests by behavior, for example `workflowServiceRejectsInvalidShareLink`.

## Commit & Pull Request Guidelines
Recent history uses concise conventional prefixes such as `feat:` and `refactor:`. Keep commits scoped to one change and write messages in the imperative mood, for example `feat: prefill compose window from share extension`. Pull requests should explain the user-visible change, list affected targets (`sgshare_desktop`, `sgshare_share_extension`, tests), and include screenshots for UI changes or extension flows.

## Configuration Tips
The app and extension share settings through `SharedConfig.swift` and the app group defaults. Avoid hardcoding secrets; keep API keys and server URLs in shared preferences so both targets behave consistently.
