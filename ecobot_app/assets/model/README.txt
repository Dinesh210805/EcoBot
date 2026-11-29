Drop the exported ecobot.litertlm here to ship the model inside the APK.

Activate with AppConfig.modelSource = ModelSourceKind.bundledAsset.
Bundle E2B (~1.1 GB), not E4B: storage cost is ~2x the model, because the
copy inside the APK cannot be freed after extraction.
