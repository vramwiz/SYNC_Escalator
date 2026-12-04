# ライセンスと共通基盤の由来

エスカレーター演出（SYNC_Escalator） Copyright (c) 2026 VRAMの魔術師

本体と自作の Delphi 用 SDK のソースコードは GNU General Public License v3.0（GPL-3.0-only）です。全文は [LICENSE](LICENSE) を参照してください。

- **SYNC_WeatherFX** から Delphi プロジェクト設定、DLL 登録、フィルターテーブル処理を継承しました。
- **SYNC_StandFan** から Delphi 用 SDK を継承しました。

- **SYNC_StepScene** から透視投影と深度バッファを使う描画処理、視点と速度トラックの扱いを継承しました。

本体は Delphi RTL、Windows GDI、Windows Imaging Component を使用します。フロア表示の字形は Windows にインストールされているフォントから取得します。

配布 ZIP には GNU GPL v3.0 の全文と本書を同梱しています。v1.0.0 の対応ソースは [GitHub の v1.0.0 タグ](https://github.com/vramwiz/SYNC_Escalator/tree/v1.0.0) から取得できます。
