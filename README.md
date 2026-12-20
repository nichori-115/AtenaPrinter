# 年賀状 宛名印刷 (AtenaPrinter)

A native SwiftUI app for macOS that prints the address side (あて名面) of Japanese postcards, with an emphasis on clean **連名** layout.
Inspired by [mcre/address-printing-on-jp-postcards](https://github.com/mcre/address-printing-on-jp-postcards).

![宛先](screenshots/1-recipients.png)

## 宛先画面の使い方
- 左上の「宛先を追加」（⇧⌘N）で1件ずつ入力できます。「取り込み」からはMacの連絡先とCSVを読み込めます。CSVはファイルを選んだあと、このアプリの見出しで読むか、列を指定するかを選べます。
- 左の一覧を「すべて」「送る」「喪中」「要確認」で絞り込み、名前・住所・郵便番号で検索できます。絞り込みは表示だけに適用され、印刷対象は変わりません。
- 一覧にフォーカスがあるときは ↑ ↓、プレビュー下の ‹ › でも前後の宛先に移動できます。虫眼鏡で拡大・縮小し、倍率をクリックすると全体表示に戻ります。
- 右の編集パネルはツールバーのボタンまたは ⌥⌘I で開閉できます。⌘クリック・Shiftクリックで複数選択するか、「すべて選択」で表示中の宛先を選ぶと、一括変更できます。1件のときは「この宛先を削除」、複数のときは「選択した宛先を削除」で消せます。削除の前に確認します。
- 「取り込み」の「住所録を空にする…」で、確認のあと宛先をすべて削除できます。差出人のパターンは残ります。
- 喪中の宛先は「送る」「送らない」の一括変更と印刷から除外されます。喪中を解除すると以前の送付設定に戻ります。

## 特徴
- **連名**: the surname is printed once and every given name starts at the same height. Every 様 lines up on one row. Choose between 頭揃え and 均等割付, and between top or centre for one-character names. With more people the font shrinks so the names stay clear of the address and sender areas
- **縦書き**: numbers become kanji (1→一), hyphens become a vertical ー, and small kana and punctuation are adjusted for vertical writing
- **Three steps**: ① 宛先 → ② 差出人 → ③ 印刷
- **宛先**: import from the Mac Contacts app (spouse and children from 関係 become 連名), or from CSV. Choose AtenaPrinter headers or map columns. Per-address 「今年は送る」 and 「喪中」 switches. Warnings for missing information
- **郵便番号 → 住所**: 郵便番号を編集したときだけ、Mac 内で検索し、空欄の住所を補います。郵便番号や住所を Apple などに送信しません。初回起動時と毎年10月1日以降の最初の起動時に、日本郵便の全国データ（約2 MB）を取得します。初回の「準備中」は手入力できます。取得に失敗すると間隔を延ばしながら3回再試行し、以前のデータがあれば引き続き使用します。
- **差出人**: as many sender patterns as you like (家族 / 自分だけ / 実家 …), each recipient can pick one, and the default applies otherwise
- **印刷**: a guided test print → position offset → final print. PDF output with one vector page per card at 100×148mm (handy for convenience-store printing)

## ビルド
Works with the Command Line Tools alone; Xcode isn't required.
```
./build.sh
open build/AtenaPrinter.app
```
In the print dialog, choose paper size 「はがき」 and scale 100%.

## CSV
`郵便番号,住所1,住所2,姓,名,連名1,連名2,…,敬称,送る,喪中,差出人` (UTF-8 or Shift_JIS). See `sample.csv`.

CSVファイルを選ぶと、読み方を確認する画面が出ます。「このアプリのCSV（見出しで判定）」は上の見出しと、`zip` / `住所` / `姓` などの別名で列を決めます。「列を指定する」では郵便番号、住所、住所2、姓、名、氏名、敬称、連名の列を選びます。「使わない」も選べます。姓と名が空で氏名がある行は、半角または全角の空白で姓と名に分けます。先頭3件の名前を見てから「取り込む」を押します。「キャンセル」では何も追加しません。

「送る」「喪中」は 1（はい）/ 0（いいえ）で保存します。喪中でも解除後の「送る」設定を保持します。旧形式のCSVは従来どおり「送る・喪中ではない・いつもの差出人」として取り込めます。

「差出人」はパターン名です。空欄は「いつもの差出人」を指します。差出人の住所や氏名自体はCSVに含まれないので、別のMacに移す際は先に同じ名前のパターンを用意してください。名前が一致しない、または重複する場合は取り込み前に確認します。
