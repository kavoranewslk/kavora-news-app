//! Kavora News app shell: shows https://kavoranewslk.github.io in a native window
//! (Android, Windows, Linux). Links to other sites open in the system browser.
//!
//! Desktop extras (v1.1): breaking-news notifications (polls the public
//! `app_notifications` feed), `kavoranews://` deep links, a manual update check, and a
//! small command API (`kv_*`) that only the Kavora website may call — see
//! capabilities/remote.json. Android extras live in Kotlin (scripts/android-setup.mjs).

use tauri::{Url, WebviewUrl, WebviewWindowBuilder};
use tauri_plugin_opener::OpenerExt;

#[cfg(desktop)]
use tauri::Manager;

const SITE_HOST: &str = "kavoranewslk.github.io";
const OPEN_PATH: &str = "/__kavora_open__";
const INIT_JS: &str = include_str!("../inject.js");

/// Hosts that may load inside the app (embedded players, site APIs). Top-level clicks to
/// these are still sent to the browser by inject.js.
const EMBED_HOSTS: &[&str] = &[
    "youtube.com",
    "youtube-nocookie.com",
    "ytimg.com",
    "googlevideo.com",
    "supabase.co",
];

enum Nav {
    Allow,
    Deny,
    External(String),
}

fn host_is(host: &str, base: &str) -> bool {
    host == base || host.ends_with(&format!(".{base}"))
}

fn decide(url: &Url) -> Nav {
    match url.scheme() {
        "tauri" | "asset" | "ipc" | "about" | "data" | "blob" => return Nav::Allow,
        "http" | "https" => {}
        _ => return Nav::External(url.to_string()),
    }
    let host = url.host_str().unwrap_or_default();
    if host == SITE_HOST {
        if url.path() == OPEN_PATH {
            return match url.query_pairs().find(|(k, _)| k == "u") {
                Some((_, target)) => match Url::parse(&target) {
                    Ok(t) if !matches!(t.scheme(), "javascript" | "file" | "data") => Nav::External(t.to_string()),
                    _ => Nav::Deny,
                },
                None => Nav::Deny,
            };
        }
        return Nav::Allow;
    }
    if matches!(host, "tauri.localhost" | "localhost" | "127.0.0.1") {
        return Nav::Allow;
    }
    if EMBED_HOSTS.iter().any(|b| host_is(host, b)) {
        return Nav::Allow;
    }
    Nav::External(url.to_string())
}

/// `kavoranews://news/my-story.html` or a site URL → the page to open in the app.
#[cfg_attr(not(desktop), allow(dead_code))]
fn deep_target(u: &Url) -> Option<Url> {
    match u.scheme() {
        "kavoranews" => {
            let host = u.host_str().unwrap_or_default();
            let mut path = String::new();
            if !host.is_empty() && host != "open" {
                path.push('/');
                path.push_str(host);
            }
            path.push_str(u.path());
            if path.is_empty() {
                path.push('/');
            }
            let mut s = format!("https://{SITE_HOST}{path}");
            if let Some(q) = u.query() {
                s.push('?');
                s.push_str(q);
            }
            Url::parse(&s).ok()
        }
        "https" if u.host_str() == Some(SITE_HOST) => Some(u.clone()),
        _ => None,
    }
}

#[cfg(desktop)]
mod updates {
    use tauri::AppHandle;
    use tauri_plugin_dialog::{DialogExt, MessageDialogButtons, MessageDialogKind};
    use tauri_plugin_updater::UpdaterExt;

    /// Checks GitHub Releases for a newer signed build and offers to install it.
    /// `manual` = the user pressed "Check for updates" (also report "up to date" / errors).
    pub async fn check(app: AppHandle, manual: bool) {
        let updater = match app.updater() {
            Ok(u) => u,
            Err(_) => return,
        };
        let update = match updater.check().await {
            Ok(Some(u)) => u,
            Ok(None) => {
                if manual {
                    app.dialog()
                        .message(format!(
                            "ඔබ සතුව නවතම සංස්කරණය ඇත (v{v}).\n\nYou have the latest version (v{v}).",
                            v = app.package_info().version
                        ))
                        .title("Kavora News")
                        .kind(MessageDialogKind::Info)
                        .show(|_| {});
                }
                return;
            }
            Err(e) => {
                if manual {
                    app.dialog()
                        .message(format!("Update පරීක්ෂා කිරීමට නොහැකි විය.\nCould not check for updates.\n\n{e}"))
                        .title("Kavora News")
                        .kind(MessageDialogKind::Warning)
                        .show(|_| {});
                }
                return;
            }
        };
        let msg = format!(
            "Kavora News නව සංස්කරණයක් ({v}) ලැබී ඇත. දැන් යාවත්කාලීන කරන්නද?\n\nA new version ({v}) is available. Update now?",
            v = update.version
        );
        let handle = app.clone();
        app.dialog()
            .message(msg)
            .title("Kavora News — Update")
            .kind(MessageDialogKind::Info)
            .buttons(MessageDialogButtons::OkCancelCustom("Update".into(), "Later".into()))
            .show(move |ok| {
                if ok {
                    tauri::async_runtime::spawn(async move {
                        if update.download_and_install(|_, _| {}, || {}).await.is_ok() {
                            handle.restart();
                        }
                    });
                }
            });
    }
}

#[cfg(desktop)]
mod native {
    //! Preferences, breaking-news polling and the `kv_*` commands (desktop).
    use serde::{Deserialize, Serialize};
    use std::{fs, path::PathBuf, sync::Mutex, thread, time::Duration};
    use tauri::{AppHandle, Manager, State};
    use tauri_plugin_notification::NotificationExt;

    const SB_URL: &str = "https://vsxrvnhqafnvxsxaovuv.supabase.co";
    const SB_KEY: &str = "sb_publishable_Xl4zTylcAV3Yn-f-4CPRQg_wAluAiu7";
    const POLL_SECS: u64 = 300;

    #[derive(Serialize, Deserialize, Clone)]
    #[serde(rename_all = "camelCase", default)]
    pub struct Prefs {
        pub notify: bool,
        pub notify_lang: String,
        pub lang: String,
        pub last_id: i64,
    }
    impl Default for Prefs {
        fn default() -> Self {
            Self { notify: false, notify_lang: "all".into(), lang: "si".into(), last_id: 0 }
        }
    }

    #[derive(Serialize)]
    #[serde(rename_all = "camelCase")]
    pub struct PrefsOut {
        notify: bool,
        notify_lang: String,
        permission: &'static str,
    }

    #[derive(Deserialize, Default)]
    #[serde(rename_all = "camelCase", default)]
    pub struct PrefsPatch {
        notify: Option<bool>,
        notify_lang: Option<String>,
    }

    #[derive(Deserialize, Serialize, Clone)]
    pub struct Notif {
        pub id: i64,
        pub title: String,
        #[serde(default)]
        pub body: Option<String>,
        #[serde(default)]
        pub url: Option<String>,
        #[serde(default)]
        pub image: Option<String>,
        #[serde(default)]
        pub lang: Option<String>,
        #[serde(default)]
        pub kind: Option<String>,
        #[serde(default)]
        pub created_at: Option<String>,
    }

    pub struct Shared(pub Mutex<Prefs>, pub PathBuf);

    fn out(p: &Prefs) -> PrefsOut {
        PrefsOut { notify: p.notify, notify_lang: p.notify_lang.clone(), permission: "granted" }
    }

    pub fn load(app: &AppHandle) -> Shared {
        let dir = app.path().app_config_dir().unwrap_or_else(|_| std::env::temp_dir().join("kavora-news"));
        let _ = fs::create_dir_all(&dir);
        let file = dir.join("prefs.json");
        let prefs = fs::read_to_string(&file).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
        Shared(Mutex::new(prefs), file)
    }

    fn save(s: &Shared, p: &Prefs) {
        if let Ok(j) = serde_json::to_string_pretty(p) {
            let _ = fs::write(&s.1, j);
        }
    }

    /// In-app banner when the window is focused, otherwise a system notification.
    fn deliver(app: &AppHandle, n: &Notif, force_os: bool) {
        let focused = app
            .get_webview_window("main")
            .map(|w| w.is_focused().unwrap_or(false) && w.is_visible().unwrap_or(false))
            .unwrap_or(false);
        if focused && !force_os {
            if let (Some(w), Ok(j)) = (app.get_webview_window("main"), serde_json::to_string(n)) {
                let _ = w.eval(&format!("window.__kavoraEmit&&window.__kavoraEmit('notification',{j})"));
            }
            return;
        }
        let _ = app
            .notification()
            .builder()
            .title(&n.title)
            .body(n.body.clone().unwrap_or_default())
            .show();
    }

    fn fetch(after: i64) -> Result<Vec<Notif>, String> {
        let mut url = format!(
            "{SB_URL}/rest/v1/app_notifications?select=id,title,body,url,image,lang,kind,created_at&order=id.desc&limit=10"
        );
        if after > 0 {
            url.push_str(&format!("&id=gt.{after}"));
        }
        let body = ureq::get(&url)
            .set("apikey", SB_KEY)
            .timeout(Duration::from_secs(20))
            .call()
            .map_err(|e| e.to_string())?
            .into_string()
            .map_err(|e| e.to_string())?;
        serde_json::from_str(&body).map_err(|e| e.to_string())
    }

    fn poll_once(app: &AppHandle) {
        let state = app.state::<Shared>();
        let (last, notify, nlang) = {
            let p = state.0.lock().unwrap();
            (p.last_id, p.notify, p.notify_lang.clone())
        };
        let Ok(mut list) = fetch(last) else { return };
        if list.is_empty() {
            return;
        }
        let max = list.iter().map(|n| n.id).max().unwrap_or(last);
        {
            let mut p = state.0.lock().unwrap();
            p.last_id = max.max(p.last_id);
            save(&state, &p);
        }
        // first run: remember where we are, don't replay old alerts
        if last == 0 || !notify {
            return;
        }
        list.sort_by_key(|n| n.id);
        for n in list.iter().filter(|n| nlang == "all" || n.lang.as_deref().map_or(true, |l| l == nlang)).take(3) {
            deliver(app, n, false);
        }
    }

    pub fn start_polling(app: AppHandle) {
        thread::spawn(move || {
            thread::sleep(Duration::from_secs(12));
            loop {
                poll_once(&app);
                thread::sleep(Duration::from_secs(POLL_SECS));
            }
        });
    }

    #[derive(Serialize)]
    pub struct Info {
        version: String,
        platform: &'static str,
    }

    #[tauri::command]
    pub fn kv_info(app: AppHandle) -> Info {
        let platform = if cfg!(windows) { "windows" } else if cfg!(target_os = "macos") { "macos" } else { "linux" };
        Info { version: app.package_info().version.to_string(), platform }
    }

    #[tauri::command]
    pub fn kv_get_prefs(state: State<'_, Shared>) -> PrefsOut {
        out(&state.0.lock().unwrap())
    }

    #[tauri::command]
    pub fn kv_set_prefs(state: State<'_, Shared>, patch: PrefsPatch) -> PrefsOut {
        let mut p = state.0.lock().unwrap();
        if let Some(v) = patch.notify {
            p.notify = v;
        }
        if let Some(l) = patch.notify_lang {
            if matches!(l.as_str(), "all" | "si" | "en") {
                p.notify_lang = l;
            }
        }
        save(&state, &p);
        out(&p)
    }

    #[tauri::command]
    pub fn kv_set_lang(state: State<'_, Shared>, lang: String) {
        if matches!(lang.as_str(), "si" | "en") {
            let mut p = state.0.lock().unwrap();
            if p.lang != lang {
                p.lang = lang;
                save(&state, &p);
            }
        }
    }

    #[tauri::command]
    pub fn kv_test_notification(app: AppHandle) {
        let si = app.state::<Shared>().0.lock().map(|p| p.lang != "en").unwrap_or(true);
        let n = Notif {
            id: 0,
            title: if si { "Kavora News — පරීක්ෂණ දැනුම්දීමක්".into() } else { "Kavora News — test notification".into() },
            body: Some(if si { "දැනුම්දීම් නිවැරදිව ක්‍රියා කරයි ✓".into() } else { "Notifications are working ✓".into() }),
            url: Some("/".into()),
            image: None,
            lang: None,
            kind: Some("manual".into()),
            created_at: None,
        };
        deliver(&app, &n, true);
    }

    #[tauri::command]
    pub fn kv_check_updates(app: AppHandle) {
        tauri::async_runtime::spawn(super::updates::check(app, true));
    }
}

#[cfg(desktop)]
fn open_deep(app: &tauri::AppHandle, urls: Vec<Url>) {
    if let Some(target) = urls.iter().find_map(deep_target) {
        if let Some(w) = app.get_webview_window("main") {
            let _ = w.navigate(target);
            let _ = w.unminimize();
            let _ = w.show();
            let _ = w.set_focus();
        }
    }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    #[allow(unused_mut)]
    let mut builder = tauri::Builder::default();

    #[cfg(desktop)]
    {
        builder = builder
            .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
                // deep links from a second launch arrive via the deep-link plugin
                if let Some(w) = app.get_webview_window("main") {
                    let _ = w.unminimize();
                    let _ = w.show();
                    let _ = w.set_focus();
                }
            }))
            .plugin(tauri_plugin_deep_link::init())
            .plugin(tauri_plugin_window_state::Builder::default().build())
            .plugin(tauri_plugin_updater::Builder::new().build())
            .plugin(tauri_plugin_dialog::init())
            .plugin(tauri_plugin_notification::init())
            .invoke_handler(tauri::generate_handler![
                native::kv_info,
                native::kv_get_prefs,
                native::kv_set_prefs,
                native::kv_set_lang,
                native::kv_test_notification,
                native::kv_check_updates
            ]);
    }

    builder
        .plugin(tauri_plugin_opener::init())
        .setup(|app| {
            let init_js = format!(
                "window.__KAVORA_VER__={:?};\n{}",
                app.package_info().version.to_string(),
                INIT_JS
            );

            #[allow(unused_mut)]
            let mut start = WebviewUrl::App("index.html".into());

            #[cfg(desktop)]
            {
                use tauri_plugin_deep_link::DeepLinkExt;
                app.manage(native::load(app.handle()));
                #[cfg(any(windows, target_os = "linux"))]
                let _ = app.deep_link().register_all();
                if let Ok(Some(urls)) = app.deep_link().get_current() {
                    if let Some(t) = urls.iter().find_map(deep_target) {
                        start = WebviewUrl::External(t);
                    }
                }
                let h = app.handle().clone();
                app.deep_link().on_open_url(move |event| open_deep(&h, event.urls()));
            }

            let nav_handle = app.handle().clone();
            let window = WebviewWindowBuilder::new(app, "main", start)
                .initialization_script(&init_js)
                .on_navigation(move |url| match decide(url) {
                    Nav::Allow => true,
                    Nav::Deny => false,
                    Nav::External(target) => {
                        let _ = nav_handle.opener().open_url(target, None::<&str>);
                        false
                    }
                });

            #[cfg(desktop)]
            let window = window
                .title("Kavora News")
                .inner_size(1280.0, 860.0)
                .min_inner_size(400.0, 600.0)
                .center();

            window.build()?;

            #[cfg(desktop)]
            {
                tauri::async_runtime::spawn(updates::check(app.handle().clone(), false));
                native::start_polling(app.handle().clone());
            }

            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running Kavora News");
}
