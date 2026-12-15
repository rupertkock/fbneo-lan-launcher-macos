# FBNeo LAN Launcher for macOS

Play a two-player Fightcade FBNeo game directly between two Macs connected to the same Wi-Fi network. The launcher uses the FBNeo emulator, Wine runtime, ROMs, and controls from your existing Fightcade 2 installation.

**[Download for macOS](https://github.com/rupertkock/fbneo-lan-launcher-macos/releases/latest)** · macOS 13 or newer · Apple Silicon and Intel builds

## Play on a LAN

1. Install Fightcade 2 on both Macs and confirm that **Test Game** can run the same game on each Mac. Close those game windows.
2. Download and unzip the release. Open **FBNeo LAN Launcher.app**, open the game library, and select the same game on both Macs. The launcher is locally signed and is not Apple-notarized.
3. On each Mac, enter the other Mac’s local IPv4 address. Choose **P1** on one and **P2** on the other, then click **啟動對戰** (Launch match) on both.

The interface is in Traditional Chinese. **我的內網 IP** is your local IP, **對方內網 IP** is your opponent’s local IP, and **記錄連線診斷** enables Wine networking diagnostics. If macOS asks for local-network access, allow it for the launcher. Fightcade’s app is detected automatically when installed in its usual location. Use **選擇 App…** to choose it manually.

The Macs must be able to reach each other directly. Guest networks may isolate devices. P1 listens on UDP 7000 and P2 on UDP 7001. This tool assumes a compatible Fightcade 2 macOS installation with bundled Wine and FBNeo. This project does not distribute ROMs or BIOS files.

## Game library (v1.2)

- Click the game selector or **管理…** (Manage) to open the searchable library. Search by game title or ROM ID.
- Star a game to put it first or view only favorites with **收藏**. Use **隱藏** (Hide) and **已隱藏 → 恢復** (Hidden → Restore) to organize the list. Your selections are saved locally.
- New ZIP files installed in the FBNeo ROM directory and its supported console folders appear automatically, within a few seconds. The manual refresh button is also available.
- Full game titles are read from existing FBNeo configuration files when available. If a game shows only its ROM ID, run it once in Fightcade Test Game and return to the launcher.
- **ROM 資料夾** opens the existing ROM directory. Hiding a game only affects the launcher’s library. Games must still be compatible with the installed FBNeo and able to run in Test Game.

## 中文快速上手

兩台 Mac 先在 Fightcade 用 **Test Game** 確認同一款遊戲能正常執行。關掉舊遊戲視窗後，解壓縮並開啟 Launcher，選同一款遊戲、互填對方的內網 IP，一人選 **P1**、一人選 **P2**，各按 **啟動對戰**。兩台 Mac 應連到同一個可互通的 Wi‑Fi 網路。

**v1.2 遊戲庫管理**：點選遊戲名稱或「管理…」即可搜尋遊戲名稱或 ROM 代號，收藏會優先排列，亦可切換到「收藏」分類。可將較少使用的遊戲隱藏，並從「已隱藏」分類恢復；ROM 檔案仍然保留。新下載的 ZIP 遊戲會自動更新至清單，亦可手動重新整理。「ROM 資料夾」可直接開啟現有資料夾。未取得完整名稱的遊戲，先在 Fightcade 執行一次 Test Game，再回到 Launcher。

遇到黑屏或 GGPO 錯誤，可勾 **記錄連線診斷** 再重試，然後按 **日誌** 開啟 `network-diagnostic.log`。公開貼出日誌前，可先遮掉內網 IP。

## Build from source

With Xcode’s Swift toolchain installed, run:

```sh
bash ./build.sh
```

The resulting universal app is at `build/FBNeo LAN Launcher.app`.

The launcher uses FBNeo’s direct-connect argument format, also used by the [Windows/Linux FBNeo LAN Launcher](https://github.com/nitsuboy/fightcade-fbneo-lan). This macOS launcher is an independent project and is not affiliated with Fightcade or FBNeo.
