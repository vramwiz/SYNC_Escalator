# SYNC_Escalator の配布 ZIP

`make_release_zip.bat` は `SYNC_Escalator.auf2`、利用案内、シーン画像、GPL ライセンス全文、共通基盤の通知を `SYNC_Escalator.zip` にまとめます。AUF2 の製品バージョンに合うカタログ末尾の項目へ、配布する AUF2 の XXH3-128 を記録します。

1. [xxHash の Windows x64 版](https://github.com/Cyan4973/xxHash/releases/tag/v0.8.4) の `xxhsum.exe` を `Win64\Dependencies\xxHash-0.8.4\` に置くか、PATH に登録します。
2. `SYNC_Escalator.catalog.json` の末尾に公開バージョンと公開日を追加します。既存バージョンの項目は残します。
3. `make_release_zip.bat` を実行します。AUF2 の標準参照先は `C:\ProgramData\aviutl2\Plugin\SYNC_Escalator` です。参照先とハッシュツールは、それぞれ `-ReleaseDirectory` と `-XxhsumPath` で指定できます。

GitHub Releases には ZIP と更新したカタログ JSON を添付します。
