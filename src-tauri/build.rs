fn main() {
    // App commands callable from the Kavora website (desktop). Generates `allow-kv-*`
    // permissions that capabilities/remote.json grants to https://kavoranewslk.github.io only.
    tauri_build::try_build(tauri_build::Attributes::new().app_manifest(
        tauri_build::AppManifest::new().commands(&[
            "kv_info",
            "kv_get_prefs",
            "kv_set_prefs",
            "kv_set_lang",
            "kv_test_notification",
            "kv_check_updates",
        ]),
    ))
    .expect("failed to run tauri-build");
}
