# Seseragi

- 仕様書 `docs/specs/app-spec.md` が唯一の正。振る舞いを変えるときは先に直し、同じコミットに入れる
- 守る決まりは 1.2 と 1.3。とくに、いいね・リポスト・返信・投稿・フォローのボタンをスクリプトから押さない
- 確かめ方：`swift test`、組み立ては `./build.sh`
- main へは直接 push しない。流れは仕様書 4.4（PR → レビュー → CI が緑 → マージ）
- 版の番号は `App/Info.plist` の 1 か所だけ。上げたら `CHANGELOG.md` に節を足す
