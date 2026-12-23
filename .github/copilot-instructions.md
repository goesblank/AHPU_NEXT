# GitHub Copilot & AI Instructions for AHPU Next

Always follow [AGENTS.md](../AGENTS.md), [docs/THEME_DESIGN_SPEC.md](../docs/THEME_DESIGN_SPEC.md), and [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) when generating or editing code in this repository:

- Use `PrismPageScaffold(skinPage: PrismSkinPage.<module>)` for all feature and secondary pages; never hardcode opaque `Scaffold(backgroundColor: Colors.white/black/Color(0xFF...))`.
- Use `PrismPalette.of(context)`, `PrismCard`, `PrismBlock`, `PrismWavyProgress`, and `PrismDisposableScope` for modal `TextEditingController`s.
- Keep `lib/core/design/prism_skin.dart` enums in sync with `docs/skin-manifest.schema.json` and run `python3 tools/check_theme_guards.py` before finishing.
- Never introduce cross-feature imports under `lib/features/<name>/`, raw `print`/`debugPrint` outside `lib/core/logging/`, plaintext campus hostnames/IPs, real student IDs (only `202512340001` in tests), or third-party copyrighted character art into the repository.
- Use single quotes (`prefer_single_quotes: true`) in Dart and verify with `flutter analyze` and `flutter test`.
