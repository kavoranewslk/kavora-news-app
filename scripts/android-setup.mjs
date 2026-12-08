// Runs after `tauri android init`: brand icons, edge-to-edge insets, release signing.
import { readFileSync, writeFileSync, existsSync, cpSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";

const GEN = "src-tauri/gen/android";
const APP = join(GEN, "app");
const fail = (m) => { console.error("android-setup: " + m); process.exit(1); };
if (!existsSync(APP)) fail("run `tauri android init` first");

// 1) Launcher icons (adaptive, navy background)
cpSync("src-tauri/icons/android", join(APP, "src/main/res"), { recursive: true });
console.log("icons copied");

// 2) MainActivity: keep content clear of the status/navigation bars and the keyboard
const walk = (d) => readdirSync(d).flatMap((f) => { const p = join(d, f); return statSync(p).isDirectory() ? walk(p) : [p]; });
const activity = walk(join(APP, "src/main")).find((p) => p.endsWith("MainActivity.kt"));
if (!activity) fail("MainActivity.kt not found");
const pkg = (readFileSync(activity, "utf8").match(/^package\s+([\w.]+)/m) || [])[1];
if (!pkg) fail("package line not found in MainActivity.kt");
writeFileSync(activity, `package ${pkg}

import android.graphics.Color
import android.os.Bundle
import android.view.View
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat

class MainActivity : TauriActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    val navy = Color.parseColor("#0B1F3A")
    enableEdgeToEdge(
      statusBarStyle = SystemBarStyle.dark(navy),
      navigationBarStyle = SystemBarStyle.dark(navy)
    )
    super.onCreate(savedInstanceState)
    val root = findViewById<View>(android.R.id.content)
    root.setBackgroundColor(navy)
    ViewCompat.setOnApplyWindowInsetsListener(root) { v, insets ->
      val bars = insets.getInsets(
        WindowInsetsCompat.Type.systemBars() or
        WindowInsetsCompat.Type.displayCutout() or
        WindowInsetsCompat.Type.ime()
      )
      v.setPadding(bars.left, bars.top, bars.right, bars.bottom)
      WindowInsetsCompat.CONSUMED
    }
  }
}
`);
console.log("MainActivity patched (" + pkg + ")");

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
