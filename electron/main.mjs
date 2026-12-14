import path from "node:path";
import { execFile } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { promisify } from "node:util";
import { fileURLToPath } from "node:url";
import { app, BrowserWindow, dialog, ipcMain, shell } from "electron";
import { startWifiRelay, wifiAppToken } from "./wifiRelay.mjs";

const execFileAsync = promisify(execFile);

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const DEV_URL = "http://127.0.0.1:5173";
const useDevServer = process.argv.includes("--dev");

// The installed app loads from disk. Chromium otherwise blocks that page
// from calling the Wi-Fi sync service on this computer.
app.commandLine.appendSwitch(
  "disable-features",
  "BlockInsecurePrivateNetworkRequests,PrivateNetworkAccessSendPreflights",
);

function resolveAppIcon() {
  const candidates = [
    path.join(__dirname, "../dist/icon.png"),
    path.join(__dirname, "../public/icon.png"),
  ];
  return candidates.find((p) => existsSync(p));
}

/** @type {BrowserWindow | null} */
let mainWindow = null;

function createWindow() {
  const icon = resolveAppIcon();
  mainWindow = new BrowserWindow({
    width: 1280,
    height: 1024,
    minWidth: 960,
    minHeight: 640,
    show: false,
    title: "LuckyGain",
    backgroundColor: "#f7f3ea",
    autoHideMenuBar: true,
    ...(icon ? { icon } : {}),
    webPreferences: {
      nodeIntegration: false,
      contextIsolation: true,
      sandbox: true,
      preload: path.join(__dirname, "preload.cjs"),
    },
  });

  mainWindow.once("ready-to-show", () => {
    mainWindow?.show();
  });

  mainWindow.on("closed", () => {
    mainWindow = null;
  });

  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    void shell.openExternal(url);
    return { action: "deny" };
  });

  if (useDevServer) {
    void mainWindow.loadURL(DEV_URL);
  } else {
    void mainWindow.loadFile(path.join(__dirname, "../dist/index.html"));
  }

  if (process.env.ELECTRON_OPEN_DEVTOOLS === "1") {
    mainWindow.webContents.openDevTools({ mode: "detach" });
  }
}

let helloScriptPath = "";

async function windowsHello(action) {
  if (!helloScriptPath) {
    helloScriptPath = path.join(tmpdir(), "luckygain-windows-hello.ps1");
    const source = readFileSync(path.join(__dirname, "windowsHello.ps1"), "utf8");
    await writeFile(helloScriptPath, source, "utf8");
  }
  try {
    const { stdout } = await execFileAsync(
      "powershell.exe",
      [
        "-NoProfile",
        "-STA",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        helloScriptPath,
        action,
      ],
      { windowsHide: true, timeout: 120000 },
    );
    const line = stdout.trim().split(/\r?\n/).filter(Boolean).at(-1) ?? "";
    if (line === "available" || line === "verified" || line === "canceled") return line;
    return action === "check" ? "unavailable" : "failed";
  } catch {
    return action === "check" ? "unavailable" : "failed";
  }
}

ipcMain.handle("hello:available", async () => (await windowsHello("check")) === "available");
ipcMain.handle("hello:unlock", () => windowsHello("unlock"));
ipcMain.handle("wifi:token", () => wifiAppToken());

ipcMain.handle("backup:save", async (event, payload) => {
  const suggested =
    typeof payload?.suggestedName === "string" && payload.suggestedName.trim()
      ? payload.suggestedName.trim()
      : "luckygain-backup.sqlite";
  const parent = BrowserWindow.fromWebContents(event.sender);
  const options = {
    title: "Save LuckyGain backup",
    defaultPath: path.join(app.getPath("downloads"), suggested),
    filters: [{ name: "SQLite database", extensions: ["sqlite"] }],
  };
  const picked = parent
    ? await dialog.showSaveDialog(parent, options)
    : await dialog.showSaveDialog(options);
  if (picked.canceled || !picked.filePath) return null;
  const filePath = picked.filePath.toLowerCase().endsWith(".sqlite")
    ? picked.filePath
    : `${picked.filePath}.sqlite`;
  const bytes = payload?.bytes;
  await writeFile(filePath, Buffer.from(bytes));
  return filePath;
});

app.whenReady().then(() => {
  if (!useDevServer) {
    try {
      startWifiRelay();
    } catch (error) {
      console.error("Wi-Fi sync failed to start", error);
    }
  }
  createWindow();

  app.on("activate", () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on("window-all-closed", () => {
  if (process.platform !== "darwin") app.quit();
});
