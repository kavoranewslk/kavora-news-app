// Runs after `tauri android init`: brand icons, native code (insets, back button, deep links,
// JS bridge, notifications, widget), release signing.
import { readFileSync, writeFileSync, existsSync, cpSync, readdirSync, statSync } from "node:fs";
import { join, dirname } from "node:path";

const GEN = "src-tauri/gen/android";
const APP = join(GEN, "app");
const fail = (m) => { console.error("android-setup: " + m); process.exit(1); };
if (!existsSync(APP)) fail("run `tauri android init` first");

// 1) Launcher icons (adaptive, navy background)
cpSync("src-tauri/icons/android", join(APP, "src/main/res"), { recursive: true });
console.log("icons copied");

// 2) Native code: MainActivity (insets, back button, deep links), JS bridge, notifications, widget
const walk = (d) => readdirSync(d).flatMap((f) => { const p = join(d, f); return statSync(p).isDirectory() ? walk(p) : [p]; });
const activity = walk(join(APP, "src/main")).find((p) => p.endsWith("MainActivity.kt"));
if (!activity) fail("MainActivity.kt not found");
const pkg = (readFileSync(activity, "utf8").match(/^package\s+([\w.]+)/m) || [])[1];
if (!pkg) fail("package line not found in MainActivity.kt");
const ktDir = dirname(activity);
for (const f of readdirSync("android/kotlin")) {
  writeFileSync(join(ktDir, f), readFileSync(join("android/kotlin", f), "utf8").replaceAll("__PKG__", pkg));
}
cpSync("android/res", join(APP, "src/main/res"), { recursive: true });
console.log("native sources installed (" + pkg + "): " + readdirSync("android/kotlin").join(", "));

// 2b) Manifest: notification permission, App Links + kavoranews:// deep links, widget receiver
const manifestFile = join(APP, "src/main/AndroidManifest.xml");
let mf = readFileSync(manifestFile, "utf8");
if (!mf.includes("POST_NOTIFICATIONS")) {
  mf = mf.replace(/(\s*)<application/, `$1<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />$1<application`);
}
if (!mf.includes("kavoranews")) {
  const links = `
            <intent-filter android:autoVerify="true">
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="https" android:host="kavoranewslk.github.io" android:pathPrefix="/news/" />
                <data android:scheme="https" android:host="kavoranewslk.github.io" android:path="/read.html" />
            </intent-filter>
            <intent-filter>
                <action android:name="android.intent.action.VIEW" />
                <category android:name="android.intent.category.DEFAULT" />
                <category android:name="android.intent.category.BROWSABLE" />
                <data android:scheme="kavoranews" />
            </intent-filter>`;
  const i = mf.indexOf("</intent-filter>");
  if (i < 0) { console.log(mf); fail("no intent-filter in AndroidManifest.xml"); }
  mf = mf.slice(0, i + "</intent-filter>".length) + links + mf.slice(i + "</intent-filter>".length);
}
if (!mf.includes("HeadlinesWidget")) {
  const receiver = `
        <receiver android:name="${pkg}.HeadlinesWidget" android:exported="false" android:label="Kavora News">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/kavora_widget_info" />
        </receiver>
    </application>`;
  if (!mf.includes("</application>")) fail("no </application> in AndroidManifest.xml");
  mf = mf.replace("</application>", receiver.trimStart());
}
writeFileSync(manifestFile, mf);
console.log("manifest patched");

// 2c) Dependencies (WorkManager for background checks) + keep rules for the JS bridge
let gd = readFileSync(join(APP, "build.gradle.kts"), "utf8");
if (!gd.includes("androidx.work:work-runtime")) {
  if (!/^dependencies\s*\{/m.test(gd)) fail("no dependencies block in build.gradle.kts");
  gd = gd.replace(/^dependencies\s*\{/m, 'dependencies {\n    implementation("androidx.work:work-runtime:2.9.1")');
  writeFileSync(join(APP, "build.gradle.kts"), gd);
}
const pro = join(APP, "proguard-rules.pro");
const keep = `
# Kavora News — JS bridge, worker and widget are used via reflection
-keepclassmembers class * { @android.webkit.JavascriptInterface <methods>; }
-keep class ${pkg}.KavoraBridge { *; }
-keep class ${pkg}.NewsWorker { *; }
-keep class ${pkg}.HeadlinesWidget { *; }
`;
const proText = existsSync(pro) ? readFileSync(pro, "utf8") : "";
if (!proText.includes("KavoraBridge")) writeFileSync(pro, proText + keep);
console.log("gradle + proguard configured");

// 3) Release signing from keystore.properties (written by CI from GitHub secrets)
const gradleFile = join(APP, "build.gradle.kts");
let g = readFileSync(gradleFile, "utf8");
if (!existsSync(join(GEN, "keystore.properties"))) {
  console.log("no keystore.properties — release build will be unsigned");
} else if (!g.includes('signingConfigs.getByName("release")')) {
  if (!/^android\s*\{/m.test(g) || !g.includes('getByName("release") {')) {
    console.log(g);
    fail("unexpected build.gradle.kts layout");
  }
  const signing = `android {
    signingConfigs {
        create("release") {
            val ksFile = rootProject.file("keystore.properties")
            val ks = Properties()
            ks.load(FileInputStream(ksFile))
            keyAlias = ks["keyAlias"] as String
            keyPassword = ks["password"] as String
            storeFile = file(ks["storeFile"] as String)
            storePassword = ks["password"] as String
        }
    }`;
  g = g.replace(/^android\s*\{/m, signing);
  for (const imp of ["import java.util.Properties", "import java.io.FileInputStream"]) {
    if (!new RegExp("^" + imp.replace(/\./g, "\\.") + "\\s*$", "m").test(g)) g = imp + "\n" + g;
  }
  g = g.replace('getByName("release") {', 'getByName("release") {\n            signingConfig = signingConfigs.getByName("release")');
  writeFileSync(gradleFile, g);
  console.log("release signing configured");
}

// 4) Avoid a white flash before the WebView paints
writeFileSync(join(APP, "src/main/res/values/kavora_colors.xml"),
  '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n  <color name="kavora_navy">#0B1F3A</color>\n</resources>\n');
const themes = walk(join(APP, "src/main/res")).filter((p) => /values(-night)?\/themes\.xml$/.test(p));
for (const t of themes) {
  let x = readFileSync(t, "utf8");
  if (!x.includes("android:windowBackground")) {
    x = x.replace(/(<style[^>]*>)/, `$1\n        <item name="android:windowBackground">@color/kavora_navy</item>`);
    writeFileSync(t, x);
  }
}
console.log("themes: " + themes.length);
