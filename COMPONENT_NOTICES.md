# ライセンスと共通基盤の由来

エスカレーター演出（SYNC_Escalator） Copyright (c) 2026 VRAMの魔術師

本体、同梱の Delphi 用 SDK、配布スクリプトは GNU General Public License v3.0（SPDX: GPL-3.0-only）です。ライセンスの全文は [LICENSE](LICENSE) にあります。

## 共通基盤

- **SYNC_WeatherFX** から Delphi プロジェクト設定、DLL 登録、フィルターテーブル処理を継承しました。フィルターテーブル処理は Syncroh2、SYNC_Lyrics、SYNC_Mine 由来の共通基盤です。
- **SYNC_StandFan** から AviUtl2 用の Delphi SDK 宣言を継承しました。
- **SYNC_StepScene** から透視投影と深度バッファを使う描画処理、カメラ経路、速度トラック積算の実装を流用しました。

本体は Delphi RTL、Windows GDI、Windows Imaging Component を使用します。フロア表示や案内板の字形は Windows にインストールされているフォントから取得します。配布資料のシーン画像は本プラグインの描画結果です。

## 対応ソース

配布 ZIP にはライセンス全文と本書が入っています。v1.1.0 の対応ソースは [GitHub の v1.1.0 タグ](https://github.com/vramwiz/SYNC_Escalator/tree/v1.1.0) から取得できます。
