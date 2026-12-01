# SYNC_Escalator の ZIP 作成

`make_release_zip.bat` は配置済みの `SYNC_Escalator.auf2` と利用案内を `SYNC_Escalator.zip` にまとめ、カタログの末尾バージョンに本体の XXH3-128 を記録します。標準の参照先は `C:\ProgramData\aviutl2\Plugin\SYNC_Escalator` です。

1. [xxHash 公式配布の Windows x64 版](https://github.com/Cyan4973/xxHash/releases/tag/v0.8.4) の `xxhsum.exe` を `Win64\Dependencies\xxHash-0.8.4\xxhsum.exe` に置くか、PATH へ登録します。
2. カタログの対象バージョンと公開日を設定します。初回は `v1.0.0` です。
3. `Setup\make_release_zip.bat` を実行します。参照先を指定する場合は `-ReleaseDirectory`、ハッシュツールを指定する場合は `-XxhsumPath` を使います。

ZIP の `SYNC_Escalator` フォルダーには、AUF2、README、画像、`LICENSE`、`COMPONENT_NOTICES.md` が入ります。GitHub Releases には ZIP とカタログ JSON を登録します。
