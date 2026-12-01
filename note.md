# SYNC_Escalator 作業ノート

## 構成

- Delphi 37.0 の Win64 メディアオブジェクト。プロジェクトと本番 AUF2 はそれぞれ `SYNC_Escalator.dproj` と `SYNC_Escalator.auf2`。
- WeatherFX から Win64 のビルド構成、ビルド後イベント、デバッガーホスト、登録ユニット、ライセンスを継承。Direct3D の法線付き頂点、編集 API、カメラ判定には StandFan の Delphi 用 SDK を使う。
- 踏段間隔は Z 方向に固定。傾斜角度は 30～35°（初期値 35°）で、傾斜区間の勾配を指定する。段数は傾斜の開始から終了までの公称ピッチ数で、上下の水平な乗降区間を別に設ける。乗降口では段差を徐々に変え、踏段を床との境界で切り詰める。
- 手すりの断面は円弧に沿って閉じ、ベルトの移動は細い印で表現する。踏段とベルトは同じ速度トラックから移動量を求める。
- 速度トラックはオブジェクト先頭から評価する。固定速度と瞬間移動は区間ごとに積算し、直線移動は区間中点、その他の曲線はフレームごとの 2 点で評価する。編集 API から速度を取得できない場合は、その時点の速度を定速として評価する。速度をオブジェクト全体で直接上書きすると、先頭からの移動量も再計算する。
- 標準角度は X・Y・Z 回転とも 0° で下側乗降口の真正面。オブジェクトの位置・回転とカメラは AviUtl2 に委ねる。カメラの深度描画を利用できない場合は、描画方向に合わせて三角形を奥から並べる。斜め方向では一部の面の重なりが近似になる。

## ビルド

IDE では `SYNC_Escalator.dproj` を開く。コマンドラインではプロジェクトルートで実行する。

```powershell
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Escalator.dproj /t:Rebuild /p:Config=Debug /p:Platform=Win64'
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Escalator.dproj /t:Rebuild /p:Config=Release /p:Platform=Win64'
```

- Debug・Release の出力先は `C:\ProgramData\aviutl2\Plugin\SYNC_Escalator\`。ビルド後イベントで DLL を AUF2 へコピーし、DLL を削除する。Release は RSM も削除する。
- DCU は構成別の `Win64\Debug\DCU` と `Win64\Release\DCU`。デバッガーホストは両構成とも `D:\aviutl2_v2.1.16\aviutl2.exe`。
- AUF2 が使用中の場合は、MSBuild の `/p:DCC_ExeOutput=検査用フォルダー` で一時的に出力先を指定できる。
- ユニットを追加するときは `.dpr` の `in` と `.dproj` の `DCCReference` を更新する。IDE で開いている場合はプロジェクトを開き直して外部更新を読み込む。

## 共通の実装・検査

- 日本語のある `.pas`、`.dpr`、Windows PowerShell 用 `.ps1` は UTF-8 BOM と CRLF にする。ユニットの責務、公開処理の入出力、ホスト所有データの有効範囲を記す。
- UI、描画、データ処理を分け、1 ユニット約 1,500 行を分割の目安にする。ホスト所有ポインターはコールバック中だけ使用し、Delphi 例外を DLL 境界へ通さない。
- 検査には本番 AUF2 を使う。通常の検査では AviUtl2 や IDE の画面を操作せず、MSBuild、模擬ホスト、実アプリでの確認を区別して記録する。
- `Setup` は WeatherFX の仕組みを継承し、初回公開時にエスカレーター専用のバッチとカタログに置き換えた。

## 2026-12-01 試作確認

- Win64 Debug・Release の再ビルドは警告 0、エラー 0。模擬ホストでは登録、5・20・50 段、面の向きと法線、上り・停止・逆転、線形／曲線補間、シークの再現性、標準描画の奥行き順を検査した。既定の送出頂点は Debug と Release で一致した。
- Release の送出三角形数は 5・20・50 段で 4,948／9,686／19,162。20 段の CPU 処理は模擬ホストでカメラの深度描画を使う経路が約 0.5 ms、並べ替える経路が約 2.2 ms。AviUtl2 本体の描画結果、GPU 時間、合成時の再生負荷は実機確認項目。
- 初期角度の真正面、下側斜め、上側からの視点を、AUF2 が送出した頂点をラスタライズして確認した。正面では水平な面を真横から見るため、踏段前面と黄色の縁が見える。
- ビルドログは `Win64/BuildLogs`、模擬ホスト検査と画像生成のソース・結果は `Win64/Verification`。検査用 Release の SHA-256 は `92F929DEBD09EDAAE469F6EC5EDF29400B6FD3182C76E35745B8B9AA72D0FF6E`。再ビルド後の配置先 AUF2（`473D34844AB6FD00B9B512C9B2609921DB0DBFD7BFC2820EECEAA69BE86703BF`）も同じ検査を通過した。

- 描画・編集 API の宣言は [AviUtl ExEdit2 Plugin SDK 配布元](https://spring-fragrance.mints.ne.jp/aviutl/index.php) のヘッダーと照合した。

## 2026-12-01 傾斜角度の追加

- 動作速度の後ろに「傾斜角度」を追加。製品の 30°・35° を参考に、1° 刻みの 30～35° とし、35° を初期値にした。従来の傾斜は 30°。 [東芝エレベータ TGシリーズ](https://www.toshiba-elevator.co.jp/elv/new/escalator/tg/)
- 水平方向の段間隔と水平な踏面を保ち、勾配に応じて床の高低差、手すり、側板を更新する。側板上端は踏段の前縁がはみ出さない高さに合わせる。手すりの模様の移動量は、傾斜部における踏段の移動量に換算する。
- Win64 Debug・Release と配置先 AUF2 を模擬ホストで検査。5・20・50 段の全6角度で中心勾配、床の高低差、水平な踏面と床の接続、面の向きと法線を確認した。範囲外の角度は両端に収まり、停止・逆転・シークの検査も通過した。
- ログは `Win64/BuildLogs/Incline*.log` と `Win64/Verification/Incline*.log`。配置した Release の SHA-256 は `43E29B633E430C2A222EDCC46109DACB9F19A00C86D125A3968E9E7E05B5D7FE`。AviUtl2 本体上の表示は実機確認項目。

## 2026-12-01 本番向け機能の追加

- 幅は 1 人幅／2 人幅で、踏段、溝数、側板と手すりの位置を設定する。手すりの断面は全幅で共通。初期値は 2 人幅・金属式。ガラス式の傾斜側板は半透明で、端のケースと枠は不透明。
- 色設定は 7 色の折りたたみ項目。上下の床長は独立して 50～250% を設定する。境界線 OFF で踏段および乗降口の境界色を省く。
- 下側・上側の側板端に表示灯を組み込む。停止・上り・下りの形状を先に組み立て、現フレームの速度の符号で表示を切り替える。床の日本語・英数字は Windows GDI の太字で字形を得て、周囲の床と同じ平面を幾何形状で分割する。字形は文字が変わったときだけ再生成する。 [Microsoft Learn の GDI フォント API](https://learn.microsoft.com/en-us/windows/win32/gdi/font-and-text-functions)
- ベルトの筒状メッシュは固定し、控えめな印だけを踏段と共通の移動量で送り出す。モデルやベルト断面を毎フレーム再構築する必要はない。
- Win64 Debug・Release は警告 0、エラー 0。両構成と配置先 AUF2 を模擬ホストで確認した。幅切り替え時のベルト断面、ガラスのアルファ、7 色、運転3状態と OFF、上下フロアの独立した Unicode 入力と空欄、境界線の ON/OFF、床長範囲、ベルトの同期、既存の段数・勾配・シークを検査した。
- 確認画像は送出頂点から作成した。AviUtl2 本体での見え方は実機確認項目。

## 2026-12-01 v1.0.0

- 踏段の手前と左右に黄色の警戒帯を設け、既存の境界線色と ON/OFF を共通で使う。模擬ホストで 1 人幅と 2 人幅それぞれの左右の生成と OFF を確認した。
- ユニットごとに責務と所有権のコメントを整理。最長ユニットは `Escalator_Model.pas` の 633 行。
- Win64 Debug・Release と配置先 AUF2 を検査。ログは `Win64/BuildLogs/Production*.log` と `Win64/Verification/Production*.log`。配布する本体の SHA-256 は `4C17F9555C05909036C9366AE312DD9E64188D3748FA04154A26B3A2CA145031`。
- 配布 ZIP とカタログは `Setup` のバッチで生成する。ZIP に README、説明画像、ライセンス全文、共通基盤の由来を含める。
