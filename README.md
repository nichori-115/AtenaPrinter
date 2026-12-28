# 年賀状 宛名印刷 (AtenaPrinter)

A native SwiftUI app for macOS that prints the address side (あて名面) of Japanese postcards, with an emphasis on clean **連名** layout.
Inspired by [mcre/address-printing-on-jp-postcards](https://github.com/mcre/address-printing-on-jp-postcards).

![宛先](screenshots/1-recipients.png)

[デモ動画](https://github.com/user-attachments/assets/38a9673b-fae3-4914-8e9d-81c3db020c32)

## 宛先画面の使い方
- 左上の「宛先を追加」（⇧⌘N）で1件ずつ入力できます。「取り込み」からはMacの連絡先・CSV・画像・テキストを読み込めます。CSVはファイルを選んだあと、このアプリの見出しで読むか、列を指定するかを選べます。
- 左の一覧を「すべて」「送る」「喪中」「要確認」で絞り込み、名前・住所・郵便番号で検索できます。絞り込みは表示だけに適用され、印刷対象は変わりません。
- 一覧にフォーカスがあるときは ↑ ↓、プレビュー下の ‹ › でも前後の宛先に移動できます。虫眼鏡で拡大・縮小し、「全体表示」で画面に合わせます（実寸ではありません）。
- 右の編集パネルはツールバーのボタンまたは ⌥⌘I で開閉できます。⌘クリック・Shiftクリックで複数選択するか、「すべて選択」で表示中の宛先を選ぶと、一括変更できます。
- 「…」（住所録の管理）の「住所録を空にする…」で、確認のあと宛先をすべて削除できます。差出人のパターンは残ります。
- 喪中の宛先は「送る」「送らない」の一括変更と印刷から除外されます。喪中を解除すると以前の送付設定に戻ります。

- 「テキスト・画像…」では1件ずつ原文と照合して追加します。対応するMac（macOS 26以降）では端末内での項目の振り分けとCSV見出しの推定が使えます。推定結果は必ず確認してください。
- CSVの同じ氏名・住所・建物名（空白を除く）は重複候補として初期状態で除外します。住所録が空でないとき、取り込み・削除前の控えを同じフォルダの `元のファイル名.previous.json` に1世代保存します。共有フォルダの場合は控えも共有されます。
- 「年賀状の記録」で送付・受取を年別に手入力できます。10月から翌年分を表示します。記録は住所録本体に保存され、CSVには含まれません。
- 印刷画面の「一覧」から宛先を選び、その1枚を試し刷りできます。「選択中」は選択した宛先のうち送付対象だけを印刷します。プリンタ別の補正は手動で保存・適用します。

## 特徴
- **連名**: the surname is printed once and every given name starts at the same height. Every 様 lines up on one row. Choose between 頭揃え and 均等割付, and between top or centre for one-character names. With more people the font shrinks so the names stay clear of the address and sender areas. 連名に「姓 名」とスペース区切りで入れると、夫婦別姓など別姓でも印刷できます
- **縦書き**: numbers become kanji (1→一), hyphens become a vertical ー, and small kana and punctuation are adjusted for vertical writing
- **Three steps**: ① 宛先 → ② 差出人 → ③ 印刷
- **宛先**: Mac の連絡先から必要な宛先だけを選んで取り込み（検索・グループ絞り込み対応。「関係」の配偶者・子は連名になります）、または CSV から取り込み。CSVはアプリの見出しで読むか、列を指定できます。Per-address 「今年は送る」 and 「喪中」 switches. Warnings for missing information. 左ペインの右クリックメニュー・Delete キー・スワイプから削除や複製ができます
- **保存場所**: 住所録はクラウド等に送信されず Mac 内（`~/Library/Application Support/AtenaPrinter/data.json`）に自動保存されます。左下の「保存先」から Finder で表示したり、USB メモリ等の任意の場所に移動することもできます。
- **郵便番号 → 住所**: 郵便番号を編集したときだけ、Mac 内で検索し、空欄の住所を補います。郵便番号や住所を Apple などに送信しません。初回起動時と毎年10月1日以降の最初の起動時に、日本郵便の全国データ（約2 MB）を取得します。初回の「準備中」は手入力できます。取得に失敗すると間隔を延ばしながら3回再試行し、以前のデータがあれば引き続き使用します。
- **差出人**: as many sender patterns as you like (家族 / 自分だけ / 実家 …), each recipient can pick one, and the default applies otherwise
- **印刷**: a guided test print → position offset → final print. PDF output with one vector page per card at 100×148mm (handy for convenience-store printing)

## インストール（DMG）
macOS 14 以降（Apple Silicon / Intel 両対応）のビルド済みアプリは [Releases](https://github.com/nichori-115/AtenaPrinter/releases/latest) から `AtenaPrinter.dmg` をダウンロードできます。

1. `AtenaPrinter.dmg` を開き、`AtenaPrinter.app` を `Applications` フォルダにドラッグ＆ドロップします。
2. Developer ID 未署名（ad-hoc 署名）のため、初回起動時に macOS にブロックされた場合は、**システム設定 › プライバシーとセキュリティ** の下に表示される **「このまま開く」** を押すか、ターミナルで以下を実行してください。
   ```bash
   xattr -cr /Applications/AtenaPrinter.app
   ```

## ビルド
Works with the Command Line Tools alone; Xcode isn't required.
```
./build.sh
open build/AtenaPrinter.app
./build.sh --dmg   # Universal Binary + build/AtenaPrinter.dmg を作成
```
In the print dialog, choose paper size 「はがき」 and scale 100%. Layout rules are in [Checks/LayoutRules.md](Checks/LayoutRules.md).

## 印刷時の注意（位置ずれについて）
- **はがきはプリンタのトレイの中央に置き、用紙ガイドを寄せて両側から挟んでください**。端に寄せたままだと印刷が枠からはみ出し、アプリの補正では直せません。位置合わせでいちばん効くのがこの置き方です。
- 印刷ダイアログでは、用紙サイズ **「はがき」**（※ **「はがき（フチなし）」** はプリンタドライバ側で自動拡大され 3〜4mm ずれるため選ばないでください）・**片面**・拡大縮小 **100%** を確認してください。
- 全体が同じ方向にずれている場合は、「③ 印刷」の **「ずれていたら補正」** で 0.5mm ずつ調整できます。
- **差出人（左下）の郵便番号は特にずれやすいためご注意ください**: 右上の宛先用郵便番号枠は日本郵便の公式規格寸法ですが、左下の差出人用郵便番号枠には公式の統一寸法規格がなく（本アプリではお年玉付き年賀はがきの図版からの推定値を採用）、はがきの種類（年賀はがき／通常はがき／絵入り等）や発行年、プリンタの紙送り個体差によって数ミリずれることがよくあります。本番のはがきに印刷する前に、必ず普通紙へ「試し刷り」をして実物のはがきに重ねて位置を確認してください。

## CSV
`郵便番号,住所1,住所2,姓,名,連名1,連名2,…,敬称,送る,喪中,差出人` (UTF-8 or Shift_JIS). See `sample.csv`.

CSVファイルを選ぶと、読み方を確認する画面が出ます。「このアプリのCSV（見出しで判定）」は上の見出しと、`zip` / `住所` / `姓` などの別名で列を決めます。「列を指定する」では郵便番号、住所、住所2、姓、名、氏名、敬称、連名の列を選びます。「使わない」も選べます。姓と名が空で氏名がある行は、半角または全角の空白で姓と名に分けます。先頭3件の名前を見てから「取り込む」を押します。「キャンセル」では何も追加しません。

「送る」「喪中」は 1（はい）/ 0（いいえ）で保存します。喪中でも解除後の「送る」設定を保持します。旧形式のCSVは従来どおり「送る・喪中ではない・いつもの差出人」として取り込めます。

「差出人」はパターン名です。空欄は「いつもの差出人」を指します。差出人の住所や氏名自体はCSVに含まれないので、別のMacに移す際は先に同じ名前のパターンを用意してください。名前が一致しない、または重複する場合は取り込み前に確認します。

## License

MIT. See [LICENSE](LICENSE).
