# 設計ノート

`CLAUDE.md` に書いた約束の**理由**と、各部の詳しい仕組み。CLAUDE.md の約束を変えたくなったら、まずここで「なぜそうしたか」を読むこと。

役割分担: 守るべき約束は `CLAUDE.md`、その理由と仕組みはこのファイル、算出方法そのものは `docs/light-simulation.md`、進捗と判断の経緯は `ROADMAP.md`。

## 設計方針: スコアを持たない

かつて `ScoreCalculator` が雲量スコア・光線スコア・総合スコアを算出していたが、**意図的に廃止済み**。現在は事実（太陽方位角・仰角・雲量・降水確率）を提示し、判断はユーザーに委ねる。

理由: 「良い光」の定義がジャンルごとに正反対だから。撮り鉄は順光を求め、ポートレートは逆光を求める。飛行機は高い太陽を厭わないが、風景は低い太陽を狙う。天体は雲量 0% だけが正解だが、他ジャンルは薄雲に価値を見出す。単一スコアは必ず誰かを誤誘導する。

`SunCondition.elevationPhaseLabel` と `SunConditionCalculator.cloudLabel` は分類ラベルであってスコアではない（コード内にもその旨のコメントがある）。**スコアを再導入しないこと。** 表示を改善する場合も、「良い/悪い」の含意を持ち込まず事実の提示に徹する。

## Architecture

### Data Layer (SwiftData)
- `ShootingSpot` — 撮影地点（名前・座標・被写体方位・カメラ向き・ジャンル・最終取得日時 `lastFetchedAt`）。`HourlyForecast` と cascade 関係
  - `subjectAzimuth` は旧 `trainAzimuth` を `@Attribute(originalName:)` でリネームしたもの
  - プロパティ追加は必ずデフォルト値付きにして軽量マイグレーションに収める（`genreRaw` のコメント参照）
- `HourlyForecast` — WeatherKit から取得した1時間ごとの雲量・降水確率・視程・天気コード（今日から7日先まで）
  - `visibilityMeters: Double?` / `conditionCode: String?` は後から足したため Optional（既存ストアの予報には値が無い）。視程 0 は「濃霧」を意味するので、欠測を 0 で埋めないこと
- `SpotGenre` — 永続化は `genreRaw: String`。ジャンルごとの UI 分岐を一手に引き受ける enum
  - `subjectAxisLabel: String?` — nil は「被写体の軸という概念が無い」＝**その UI 自体を出さない**契約（`landscape` が該当）
  - `showsDirectionArrow: Bool` — 軸が進行方向を持つか（鉄道は true、滑走路は両方向なので false）

### Services
| ファイル | 役割 |
|---------|------|
| `Services/SolarCalculator.swift` | NOAA 算法で太陽の方位角・仰角を計算。UTC 入力、`SolarPosition(azimuth:elevation:)` を返す。加えて `sunTimes(...)`（日の出・日の入り、二分法 `refineCrossing` で精緻化、白夜・極夜は nil）と `goldenHourWindows(...minElevation:maxElevation:)`（仰角の窓を 10 分刻みで走査。上下限が引数なので**負の仰角を渡せば薄明の窓も算出できる**） |
| `Services/WeatherService.swift` | WeatherKit の async/await ラッパー（`enum WeatherService`）。`cloudCover`(0-1) と `precipitationChance`(0-1) を 0-100 の Int に変換。`refresh`（単一地点）。**取得成功後にのみ既存 forecasts を差し替える**ため、圏外で失敗しても手元の予報が消えない — この順序を崩さないこと。`previewForecast`（未登録座標用）は SwiftData に書かず `(fetchedAt, samples)` を返すのみで、約1kmメッシュに丸めたキーでメモリキャッシュする（`fetchedAt` はキャッシュ当時の時刻。呼び出し時刻を返すと1時間前のキャッシュを「たった今取得」と表示してしまう）。取得結果の書き込みは `store(_:into:context:)` に集約してある |
| `Services/JMAForecastService.swift` | 気象庁の発表予報（府県天気予報・週間天気予報）を取得し、値を変えずに日ごとへ並べ直す。下記「気象庁の発表予報は転載に徹する」 |
| `Services/ForecastCondition.swift` | 保存した WeatherKit の天気コード（rawValue）を表示用に戻す。文言は Apple のローカライズをそのまま使う（約40ケースを自前で和訳すると WeatherKit の追加に追従できず、同じ天気を別の言葉で呼ぶことになる） |
| `Services/WeeklyForecastDigest.swift` | 時間別の予報を**日中（日の出〜日の入り）だけ**で日ごとに畳む。雲量は平均、降水確率は最大（平均だと「夕方だけ強く降る」日が均されて消える）。日中の予報が無い日はその日の全予報にフォールバックする |
| `Services/SunConditionCalculator.swift` | 太陽位置と予報を突き合わせて `SunCondition` を組み立てる。雲量の分類ラベル・アイコンもここ。時刻に対する雲量は `nearestForecast`（最も近い1時間ごとの予報。補間はしない）で解決する |
| `Services/LightGeometry.swift` | カメラ方位と太陽方位から光の入射区分（順光・サイド光・逆光の8区分）と影の方位・長さを導く。**分類の呼び名であってスコアではない** |
| `Services/SunLightTransform.swift` | 真北0°・時計回りの角度系を RealityKit のワールド座標（**X+=東、Y+=上、Z+=南**）へブリッジ。太陽光の向き・強度・色（低い太陽ほど橙）と、被写体の回転を担う。方位→ワールド方向の変換は `worldDirection(azimuth:elevation:)` に集約（3D 側で三角関数を直接書かないこと）。直射光 `sunlightComponent` と天空光 `skylightComponent` は**役割を分けてある**（下記） |
| `Services/TrainSceneBuilder.swift` | アセットを使わずプリミティブのみで**ジャンル別の**被写体シーンを組む（地面・方位マーカー・太陽マーカーは共通、被写体だけが変わる）。`buildScene(genre:)` にデフォルト値は付けない（渡し忘れて風景に列車を描くのを防ぐ）。`trackName` は**回転の適用対象となる被写体の入れ物**で、鉄道なら軌道、飛行機なら滑走路と機体をまとめて指す（列車・機体だけ回すとレールや滑走路が南北に固定されたままになる）。値が `"track"` なのは鉄道から始めた名残。`rootName` / `trackName` は `Train3DScene` の update クロージャから名前で引かれるので、変えるなら参照側も揃える。詳細は下記「3D の被写体はジャンルで変わる」 |
| `Services/TerrainElevationService.swift` | 公開の地形標高 API（Open Topo Data、SRTM90m。API キー不要だがサードパーティの無料公開インスタンスなので不安定・低速なことがある）で周辺地形から `sunriseRidgeElevation` / `sunsetRidgeElevation` を自動推定する。正東・正西を挟んで ±20° の3方位 × 5距離（1〜40km）をサンプルし、最も高く見える角度をその側の稜線とする粗い推定（`ShootingSpot` が東西それぞれ1つの仰角しか持たないことに合わせてある）。失敗しても呼び出し側の既存値は変えない — `RidgeEstimateButton`（`InteractiveSimulatorView` から呼ぶ）がエラー文言を出すだけに留め、推定値はあくまで地点の稜線値に流し込む目安で、別枠の「確定値」にはしない |

### 予報の「無い」を 0 と混同しない

`SunCondition.cloudCover` / `precipitationProbability` は **`Int?`**。`SunConditionCalculator.nearestForecast(...)` は該当時刻の予報が無い（forecasts が空、または最近傍でも tolerance = 1時間 を超えて離れている）とき **nil を返す**。

予報は取得時点から7日先までしか無いのに日付選択に上限は無いため、この区別が無いと「3ヶ月先＝雲量 0%＝快晴」という誤情報が出る。太陽位置は任意の日付で正しく計算できる（風景・天体用途で必要）ので、日付選択を制限するのではなく **nil を「予報なし」と表示する**方針を採っている。

`cloudIcon(_:)` / `cloudLabel(_:)` も `Int?` を受け、nil では `questionmark.circle` / 「予報なし」を返す。新しい表示を足すときは、nil を `?? 0` で潰さないこと。

**予報は観測ではない。** 3日前に取った予報と5分前に取った予報が同じ見た目で並んでいると、数字をどこまで信じてよいかが判断できないため、`lastFetchedAt` を `ForecastFreshnessLabel` で画面に出す。ただし**古いことを警告はしない** — 圏外で更新できない場所でも手元の予報は使えるし、古さをどう扱うかは使う人の判断。

### 予報は加工せずに出す

画面が使う値は `nearestForecast`、つまり WeatherKit が返した1時間ごとの予報そのもの。スライダーも自動再生も 15 分刻みで動くので、時刻を送ると雲量と、それに連動する影の濃さ・空の色・3D の光量は1時間単位で段付きに変わる。これは意図した動き。

以前は前後の予報を線形補間して滑らかにしていたが、2026-12-24 にやめた。気象庁の [Q&A](https://www.jma.go.jp/jma/kishou/minkan/q_a_m.html) は次のように整理している。

- 海外の気象事業者等の予報を、内容や意味を変えずに提供するだけなら、提供する側の予報業務許可は要らない
- 独自の補正や加工で新たな予報を作ると許可が要る。数値予報の格子点値についての問では、元のデータに無い**時刻**の値を算出する処理も「独自の予想」にあたるとしている

`DailyCloudChart` の雲量も同じ理由で階段状に描く（曲線でつなぐと途中の値を示してしまう）。

週間表示の集計（`WeeklyForecastDigest`）と、雲量・視程から導く言葉（`ShadowSharpness` / `Clarity`）の扱いは、このQ&Aだけでは決められない。気象庁への確認が済むまで、予報から新しい値や言葉を導く表示を増やさないこと。

### 気象庁の発表予報は転載に徹する

予報の提供元は設定（`SettingsView` / `ForecastSource`）で WeatherKit と気象庁を切り替える（2026-12-24）。既定は WeatherKit。

**使うのは数値予報モデル（MSM / GSM）ではなく、発表された予報。** 上の Q&A では、格子点値を特定地点の予報として出すのは「独自の予報」で許可が要り、発表された予報の転載は許可が要らないと整理されている。気象庁ホームページは出典を書けば利用できる（[利用条件](https://www.jma.go.jp/jma/kishou/info/coment.html)）。

- **雲量を推定しない。** 発表に雲量は無い。「晴れ」を 20% などに置き換えるのは独自の加工なので、気象庁モードでは `cloudCover` は nil のまま（図は下記「雲量が分からないときは向きだけを描く」。もともと雲量が無い提供元なので「影の出方は不明」とは書かず、光の向きだけを言う。`ForecastSource.publishesCloudCover`）。インフォバーの雲量の欄には、代わりに選んでいる日の天気（天気コードの名称）をそのまま出す。1日単位の発表なので「この日の天気」と書き、時刻の値に見せない
- 地図のカードで週間予報を閉じていても、`JMAForecastSection` は `isExpanded: false` で残す（予報の取得を受け持つ）。出典・区域名・発表時刻（`JMACredit`）と WeatherKit の帰属表示は、カードの中身がスクロールしても隠れないよう、スクロールの外に置く
- **提供元を混ぜない。** 気象庁モードでは WeatherKit を取得せず、手元に残っている予報も使わない。発表が無い場所（国外・海上）でも WeatherKit に黙って戻さない
- 地点ではなく**区域**の予報なので、区域名・発表官署・発表時刻・出典を必ず添える。府県天気予報と週間予報では区域の広さが違うため、日ごとに持つ
- チップに天気アイコンを付けない（「晴後雨」を1つの絵にすると意味が変わる）。6時間ごとの降水確率から日の代表値も作らない（「—」にする）
- 天気の本文は英語表示でも日本語のまま。チップの英語は気象庁の予報ページが使う名称（`JMAWeatherCodes.json`）で、自前で訳さない

区域の決め方: 座標 → 市町村コード（国土地理院の逆ジオコーダ）→ `area.json` の class20 → class15 → class10 → office。1市町村が2つの予報区域にまたがる 15 市町村（仙台市・郡山市・豊田市など）は座標だけでは決められないので、使う人に選んでもらい `jmaCityCode` に残す。十勝（014030）と奄美（460040）は単独のファイルが無く、014100 と 460100 に入っている。

`/bosai/` の JSON は予報ページが内部で読んでいるもので、**公開 API としての保証は無い**。形が変わったら解析エラーにして手元の予報を残す（別の区域の値で埋めない）。天気コードの名称は 2026-12-24 時点の予報ページから写した。

### 光の向きは「4つの手がかり」を重ねて伝える

シミュレーターの目的は、時刻を動かしたときに **光の当たり方の変化が一目で分かる**こと。太陽マーカーを円周上で動かすだけでは変化が小さく読めなかったため、`SimulatorCanvas` は次を重ねて描いている。どれか1つを外すと途端に読めなくなるので、削るときは注意する。

1. 空の色（`SkyPalette`、太陽仰角と雲量に連動。夜・薄明・ゴールデンタイム・日中で背景そのものが変わる）
2. 被写体マーカーの明暗の塗り分け（太陽側の半円が明るい）
3. 太陽の反対側へ伸びる影（`LightGeometry.shadowLengthRatio`、低い太陽ほど長い）
4. 太陽から被写体へ向かう矢印つき平行光線

### 雲量は「光の絵」そのものを変える

太陽位置だけで図を描くと、雲量 50% の日も 100% の日もまったく同じ絵になり、天気は図の外の数字でしかなくなる。他の Sun position 系アプリと区別がつかなくなる原因がここにあったため、**雲量は上の 4 つすべてに効かせている**（`SimulatorCanvas` は `cloudCover: Int?` を必須引数で受け取る。デフォルト値を付けないのは、新しい呼び出し側が渡し忘れて快晴の絵を描くのを防ぐため）。

強さの係数と区分は `LightGeometry` に集約してあり、**表現ごとに別々の数値を持たせないこと**:

- `directSunFraction(cloudCover:isOccludedByRidge:)` — 直射光の残存割合（0.08...1）。影の濃さ・光線の不透明度・面の明暗・3D の直射光量がすべてこれを通る。2D と 3D で同じ時刻の光の強さが食い違わないよう、`SunLightTransform.sunlightComponent` も同じ関数を使う。`isOccludedByRidge` が true（下記「稜線遮蔽」）なら雲量に関わらず 0
- `shadowSharpness(cloudCover:isOccludedByRidge:)` — `crisp` / `soft` / `absent` / `unknown` の 4 区分。**描画の閾値もこれを使う**。影を描くかどうかと、画面の文字が「影は出ない」と言うかどうかが別々の数値で決まっていると、絵と言葉が食い違う
- `description(illumination:cloudCover:)` — 「順光 ・ 輪郭の柔らかい影」のような一続きの文言。俯瞰図のキャプションと 3D 画面が共有する。面の明暗（`faceDescription`）まで言うのは影が `crisp` のときだけ（曇天で「正面が全面的に照らされる」は嘘になる）

- `clarity(visibilityMeters:)` — `clear` / `slightHaze` / `haze` / `fog` / `unknown`。**雲量とは別の変数**なので `ShadowSharpness` に混ぜない（雲は光の**強さ**を、視程は光の**届く距離**を決める。快晴でも遠景が白く霞む日がある）。`description` が視程に言及するのは実際に遠景が失われる `haze` / `fog` のときだけ — 抜けている日に毎回「遠景まで抜ける」と書いても情報にならず、霞んだ日の一言が埋もれる

**この語彙は一覧行にも出す**（`LightVocabularyLabels`）。40pt のサムネイルでは光の向きの気配しか伝わらず、仰角と雲量の数字だけが並ぶ行は他の Sun position 系アプリと同じ見た目になる。行に出すときも文言は `LightGeometry` から取り、**別の言い回しを作らないこと**（行と詳細画面で呼び方が違うと、同じ状態を指しているのか読み手に分からなくなる）。太陽が地平線下のときは影の話をしない — 直射光が無いのに「くっきりした影」と言うのは嘘なので、`ShadowSharpnessLabel` は `Illumination` を受けて自分で何も描かない。

**雲量が分からないときは向きだけを描く**（`cloudCover` が nil。予報の範囲外と、雲量を発表しない気象庁モード）。以前は快晴と同じ絵に破線の縁を付けていたが、気象庁が「雨」と発表している日まで晴れて見えた（2027-01-02 に変更）。太陽の位置だけで決まるものは描き、雲しだいのものは描かない:

- 描く: 光線の向き、被写体のどちら側が照らされるか、影の向きと長さ（破線の輪郭だけで、塗らない）
- 描かない: 青空・夕焼けの色（空は明るい無彩色）、差し込む光の色、夕日の橙。3D も同じで、白い光と薄い影にする
- 円盤の縁は破線、文言は「影の出方は不明」（気象庁モードでは言わない）
- **「雨だから曇天の絵にする」はしない。** 天気の文章から雲量を決めることになり、1日単位の発表なので「晴れ後雨」を何時から曇らせるかも決められない
- 夜と薄明の色は変えない（暗さは太陽の高さだけで決まる）

雲量による見え方の違いは実機では確かめにくい（その日の予報に曇天の時刻が無ければ晴れの絵しか出ない）。`SimulatorCanvas.swift` 末尾の `#Preview「雲量による見え方の違い」` に 0 / 40 / 70 / 100 / 予報なし を並べてあるので、描画を変えたらそこで確認する。

### 稜線遮蔽は日中にも効く（`LightGeometry.Illumination.occludedByRidge`）

日の出・日の入りの時刻をずらすだけでは、谷間の地点で「日の入りは 18:20 だが実際は 15:00 に西の稜線へ隠れて以降ずっと直射光が無い」という日中の遮蔽を表現できない。`LightGeometry.isOccludedByRidge(sunAzimuth:sunElevation:sunriseRidge:sunsetRidge:)` が太陽の方位（真南より東か西か）で `sunriseRidgeElevation` / `sunsetRidgeElevation` のどちらと比較するかを選び、仰角がそれを下回れば「稜線に隠れている」と判定する。`SolarCalculator.sunTimes` が使うのと同じ2つの値を、日の出・日の入りの瞬間だけでなく一日の任意の時刻へ広げたもの。

- `Illumination` に `occludedByRidge` を追加（`belowHorizon` とは別区分。太陽は地平線上にあるが直射光が届かない状態で、影の話はできない点は `belowHorizon` と同じだが、方位はまだ意味を持つ）。`illumination(cameraAzimuth:sunAzimuth:sunElevation:isOccludedByRidge:)` は地平線下の判定を稜線判定より先に置く（太陽が出ていないことはカメラ向きを知らなくても言えるため）
- `directSunFraction` / `shadowSharpness` はどちらも `isOccludedByRidge` を受け、true なら雲量計算を待たず遮蔽を優先する（雲が無くても稜線の下では光が届かない）
- `SimulatorCanvas` / `Train3DScene` / `SunLightTransform.sunlightComponent` / `SunConditionCalculator.incidenceWindows` はすべてこの1つの判定を通す。**表現ごとに稜線判定を持たせないこと**（雲量のときと同じ理由）
- **方位ごとに遮蔽の高さが変わる地点（特定方位だけを隠すビルなど）は表現できない**。東半分・西半分それぞれ一律の仰角として扱う、山向けの粗い近似のまま

**`SimulatorCanvas` の中心は被写体**（カメラではない）。カメラは「カメラ方位の逆方向」に置き、画角を扇で描く。カメラを中心に据えるとカメラ・被写体・太陽の三者関係が潰れて順光・逆光が読めなくなる。

同じ図を一覧行の 40pt サムネイルから全画面まで使い回すため、`Detail`（thumbnail / standard / full）で要素を出し分けている。サイズは半径から算出するので、新しい要素を足すときも固定値ではなく半径比で決めること。

3D 側も同じ問題を抱えていた。**直射光と天空光を分けてある**のがその対策で、崩さないこと:
- 天空光（`skylightComponent`）は真上から当てる。方向を持たせると太陽が作る影と競合して、時刻を変えても陰影が変わらなくなる
- 直射光（`sunlightComponent`）は天空光より一桁強く、`DirectionalLightComponent.Shadow` を必ず付ける。地面に落ちる影が「どちらから光が当たっているか」の主要な手がかり
- 曇天では直射を大きく落とし、その分を天空光が拾う（＝影が出ない）。実際の曇りの見え方に一致する
- 地面の方位マーカー（N は赤）は、カメラを自由に回せる 3D で方角を見失わないために必要
- 進行方向の回転は**軌道（`trackName`）ごと**に掛ける。道床・枕木・レール・列車を同じ入れ物に入れてあるのはこのため

### 3D の被写体はジャンルで変わる

俯瞰図（`SimulatorCanvas`）はジャンルでアイコン・軸の描き方を出し分けているのに 3D が列車固定だと、**同じ統合画面の中で俯瞰図は山を描き 3D は列車を描く**ことになる。`TrainSceneBuilder.buildScene(genre:)` が鉄道＝軌道と列車 / 飛行機＝滑走路と機体 / 風景＝山塊 / その他＝簡易人型を出し分ける。

**被写体の全高は全ジャンルで `subjectHeight`（0.4 単位）に揃える。** シーンは実寸ではない（列車の長さ 1.0 単位、地面 6 単位）ので、ジャンル別に実寸で作ると山が地面に載らない。揃える理由は影で、`LightGeometry.shadowLengthRatio` は被写体高さの倍数（最大 6 倍）を返すため、高さが違うと同じ仰角でも影の伸び方が変わり「低い太陽ほど影が長い」という読みが壊れる。実寸（メートル）は `SpotGenre.subjectHeightMeters` が別に持ち、**見た目とは切り離す**。

- **風景は `trackName` の入れ物を作らない。** 軸の概念が無い（`subjectAxisLabel == nil`）ジャンルには向ける方位が存在しないので、回せる入れ物を置かないことで構造として表す。`Train3DScene` の update は被写体の有無とライトの更新を別々の分岐にすること — 1 つの `guard` にまとめると、風景で太陽も空も動かないシーンになる
- 風景の山塊は主峰＋副峰の 2 つ。単一の円錐だと時刻変化が「明るい斜面の回転」しか出ないため、主峰の影が副峰へ伸びて稜線が沈む変化を作る。**副峰は東側**（西の太陽なら影は東へ伸びる。南西に置くと年間を通してほとんど掛からない）
- 飛行機の機体に**進行方向の矢印は付けない**（`showsDirectionArrow == false`）。風向で運用滑走路が反転するため、機首の向きを 1 つに固定すると半分の日で嘘になる。軸の伸びる向きはセンターラインの破線が担う（枕木と同じ役）。垂直尾翼は機体で最も高く影の主発生源なので必ず入れる
- その他の被写体は頭を球にする。軸対称で光の向きが最も滑らかに読め、俯瞰図の被写体マーカー（円の半円塗り分け）と同じものを 3D で見せられる
- `InteractiveSimulatorView` の進行方向スライダーは、軸を持たないジャンルでは出さない。`subjectAxisLabel` の nil を既定ラベルで代用して意味のない方位スライダーを出さないこと

### View Hierarchy
```
ContentView (TabView)
├── SpotMapView                MapKit地図。タップで下部に SpotConditionCard を表示。太陽の方位を地図上に線で描画
│   └── SpotConditionCard      日時選択＋SunConditionSummaryBar。タップ座標の即時保存（quickSave）もここ
│   └── SettingsView           予報の提供元の切り替え（地図の左上の歯車から sheet）
├── SpotListView               地点一覧（名前と座標だけ）。行をタップすると地図タブに切り替えてその地点を開く（`ContentView` の `spotToShow` 経由）
│   └── InteractiveSimulatorView  3D＋俯瞰図＋雲量チャートを1本の時間軸で束ねた統合画面。地点の「詳細画面」を兼ねる
│       └── YearlyLightView    月 × 時刻で入射区分を敷いた年間グリッド（push）。「いつ行くか」を季節の軸で見る
└── RidgeCaptureView           カメラ映像に太陽の軌道を重ね、稜線との交点をタップして「太陽が稜線に隠れる時刻」を出す（実機のみ）

共有コンポーネント:
├── SimulatorCanvas            俯瞰の光線シミュレーター図（SwiftUI Canvas）。.full / .compact の2スタイル
├── SkyPalette                 太陽仰角＋雲量 → 空の色。俯瞰図の円盤と3D画面の背景で共有
├── SunConditionSummaryBar     仰角・フェーズ・雲量・視程・降水確率を並べるインフォバー（最大4セル）
├── WeeklyForecastStrip        週間予報を1日1チップで横並びにした帯。地図カードで日付を切り替える
├── JMAForecastSection         気象庁の発表予報の欄。気象庁モードで WeeklyForecastStrip と出典表示に代わる
├── ForecastFreshnessLabel     予報をいつ取得したかの表示（`lastFetchedAt`）
├── LightVocabularyLabels      一覧行に光の向き（IncidenceLabel）と質（ShadowSharpnessLabel）を言葉で出す
├── DailyCloudChart            1日の雲量推移（Swift Charts）。日の出・日の入り・ゴールデンタイム帯を重ね、ドラッグで時刻スクラブ
├── CameraHeadingBadge         3D に重ねる「いまどの向きから見ているか」の方位表示
└── Train3DScene               被写体への光の当たり方を見る RealityKit シーン（画面ではなくシーン）。カメラは自前で持ち、視点方位を Binding で外に出す
```

- `SimulatorCanvas`（`Views/SimulatorCanvas.swift`）は `InteractiveSimulatorView` から使う
- 被写体の進行方向（`subjectAzimuth`）を決める場は `InteractiveSimulatorView` の1本の時間軸に一本化してある（かつては別 sheet の `TrainLight3DSimulatorView` が独自に持っていたが、1日の推移を見ながら向きを試せた方が実用的なので統合した）。度数のスライダーだけでは実際の線路・滑走路がどちらを向いているか分からないため、進行方向スライダーの直下（同じアコーディオン `isDirectionExpanded` の中。保存前のプレビュー地点では開いて、保存済み地点では閉じて始まる — 向きは最初に一度決めれば済み、閉じれば 3D と俯瞰図がすぐ見える。軸を持たないジャンルでは地図は単独で置く）の `mapSection` を `MapReader` でタップ位置→座標に変換し（`SpotMapView` と同じ変換手段）、`spotCoord.bearing(to:)`（`Extensions.swift`）で方位を出して地図をタップするだけで進行方向を設定できるようにしてある。ロックや明示の保存ボタンは無く、スライダーのドラッグ終了時・地図タップ時に即 `spot.subjectAzimuth` へ書き込む（`saveSubjectAzimuth()`。保存済み地点ならその場で `modelContext.save()`）。保存前のプレビュー地点ではその値がその後の「保存」で地点ごと引き継がれる
- `Train3DScene` を画面から切り出してあるのは、RealityKit のシーン構築・更新ロジックと SwiftUI の画面構成を分けるため

### 光の向きは日をまたいでも変わらない（比較タブを廃した理由）

**1週間では太陽の方位はほとんど動かない。** 東京で7日後の同時刻を比べると、方位の差は 0.7〜4.4°（`SolarCalculator` で実測）。入射区分は 45° 刻みなので、区分が変わることはまず無い。

このため「日 × 時刻」で光の向きを面に並べても、色は列ごとに一定になり、実際に日ごとに変わるのは雲量だけになる。それは `WeeklyForecastStrip` がすでに見せているもので、7日×時刻グリッド（E-2）は事実上その焼き直しだった。**作る前に検算すること。**

同じ理由で比較タブも廃止した。その後、一覧に置いていた日時ピッカーと光・天気の表示もやめ、一覧は地図で地点を開くための入口だけにした（光と天気は地図のカードと詳細画面で見る）。

日をまたぐ比較に意味が出るのは**月・季節の単位**（順光が来る時期が変わる）。それが `YearlyLightView`（縦＝12か月・代表日は各月15日、横＝0〜24時、色＝入射区分）で、`SunConditionCalculator.monthlyIncidenceWindows` が `incidenceWindows` を月ごとに回すだけの実装になっている。**雲量は載せない**（予報が7日分しか無いから、ではなく、光の向きは天気と無関係に決まるから）。

**統合画面の中には置かないこと。** 軸が「日の中の時刻」から「月」へ変わるので、同じ画面に重ねると1本の時間軸で連動しているように読める。統合画面の末尾から push する別画面にしてある。

### 統合画面は「1本の時間軸」が要

`InteractiveSimulatorView` は 3D・俯瞰図・雲量チャート・地図を**同じ時刻で同時に**見せる画面。以前は 3D が別 sheet で独自の時刻スライダーを持っていたため、光の当たり方と雲量の推移を突き合わせられなかった。この画面の価値は各要素の合計ではなく連動そのものにあるので、**要素ごとに別の時刻を持たせないこと。**

- 操作系（日付・雲量チャート・時刻スライダー・再生ボタン）は `safeAreaInset(edge: .bottom)` で下部に固定する。時刻を動かしながら上の 3D と俯瞰図を見る画面なので、操作のたびにスクロールが要るのでは意味を成さない。雲量チャートと入射区分の文言は日付行の山形ボタン（`isChartExpanded`）で畳め、畳むと日付と時刻スライダーだけが残る（時刻の連動は畳んでも崩れない）
- 入射区分（順光・サイド光・逆光）が続く時間帯を、雲量チャートの下端に帯として敷く（`SunConditionCalculator.incidenceWindows` → `DailyCloudChart`）。**「いつ順光か」を時刻を送って探させないため**のもので、同じ時間軸に雲量カーブと重なることで「順光でかつ雲が少ないのはいつか」が読める。**順光だけを抜き出して並べないこと** — 逆光を待つ人には逆光の時間帯が同じだけ重要で、抜き出した時点で「順光を狙うアプリ」になる。文字で出すのはいま選んでいる時刻を含む 1 つだけ（帯と同じ色にして凡例を省く）。雲量による絞り込み（「順光かつ 30% 以下」）は作らない。閾値を UI に持たせると、その閾値が「良い天気の定義」になる
- 影の実長さ（`LightGeometry.shadowLength`）は「影の長さ 約5.7 m（高さ 4.1 m 基準）」として文字で出し、俯瞰図の円盤の下に地図を敷いて、その上に影を実寸で描く（`SimulatorCanvas(mapCenter:)`。縮尺は円盤の半径＝影の上限の約 1.1 倍）。高さは仮定値なので基準を併記し、`subjectHeightMeters` が nil のジャンル（風景）では出さない。上限で頭打ちになったら「24 m 以上」と断る（低い太陽の影は際限なく伸びるので、頭打ちの値を言い切ると嘘になる）
- 自動再生（`runPlayback`）は 0.25 時間ずつ 90ms 間隔で送り、1 日をおよそ 9 秒で回る。影が回り、空の色が変わり、3D の陰影とチャートのカーソルが同時に動く様子が、この画面の説明そのものになる
- スライダーのドラッグ（`onEditingChanged`）とチャートのスクラブ（`DailyCloudChart.onScrub`）は再生を止める。止めないと送られる値とドラッグした値が奪い合う
- 日別の 96 点は `@State` に持ち、`dayKey`（月日＋予報件数）が変わったときだけ再計算する。時刻を動かすたびに計算し直していると自動再生が目に見えて重くなる

**地点の「詳細画面」はこの画面に一本化してある。** かつて `SpotListView` は別に `SpotDetailView`（地点情報・天気取得ボタン・時間別一覧）を持っていたが、時間別の状況は `InteractiveSimulatorView` のスライダー＋チャートで同じことがより実用的に確かめられ、二つの「詳細画面」が同じ地点・同じ時刻で違う情報を言う食い違い（カメラ向き未設定時の順光判定など）も生んでいた。被写体軸・カメラ向き・ジャンル・稜線（自動推定と「稜線の微調整」アコーディオン内のステッパー）・削除はこの画面で直接操作し、ツールバーの編集ボタンは地点名の変更（アラート）だけを受け持つ。天気の手動再取得ボタンは残すが、保存前のプレビュー地点（`spot.modelContext == nil`）では出さない — `WeatherService.refresh` は SwiftData への書き込みを伴うため、まだ登録していない仮 spot に対して呼ぶと「保存するまで SwiftData に存在しない」という前提が崩れる

### 3D のワールド座標は「北が Z−」

`X+=東、Y+=上、**Z+=南**`。北を Z+ に置いてはいけない。

RealityKit は右手系で、観察者の右手方向は「前方 × 上」で決まる。北を Z+ にすると北を向いたときの右手が西になり、**シーン全体が東西の鏡像になる**。

```
Z+ = 北: (0,0,1) × (0,1,0) = (-1,0,0) = 西  ← 鏡像
Z+ = 南: (0,0,-1) × (0,1,0) = (1,0,0) = 東  ← 正しい
```

方位マーカーも列車も太陽光も同じ変換を共有するため、間違っていても内部的には一貫して見え、「N と書かれた方を列車が向く」ことだけは合っている。**鏡像であることに気付けないのが厄介な点**なので、`TrainSceneBuilderTests.northIsNegativeZSoThatEastIsOnTheRight` で座標系そのものを固定してある。

- 方位からワールド方向への変換は `SunLightTransform.worldDirection(azimuth:elevation:)` に集約する。カメラ位置もライトの向きも方位マーカーもこれを通すこと。各所で三角関数を書くと取り違えが再発する
- 回転はヨー（Y 軸）とピッチ（X 軸）の合成で作る。`simd_quatf(from:to:)` は始点と終点が正反対のとき回転軸が定まらず、水平回転のはずが上下反転を返す。北が Z− になったことで**方位 0° がちょうどその正反対のケース**に当たる
- シーンはローカル +Z を進行方向としている（RealityKit の標準は −Z 前方）。そのため**ローカル +X は進行方向の左**（右手 = 前方 × 上 = −X）。左右非対称なものを足すときは注意

### カメラ向きは「3D で見ている方向」

`spot.cameraAzimuth` は順光・逆光の判定基準であり、俯瞰図のカメラ位置と画角の扇もこれで描く。**その値を 3D の視点方位そのものとして定義してある。** 3D を回すと俯瞰図のカメラが動き、「順光 ・ くっきりした影」の文言も同時に変わる。

かつては 3D が `.realityViewCameraControls(.orbit)` の自由回転で、`cameraAzimuth` とまったく無関係だった。同じ画面で二つの違うカメラを見せることになり、「カメラ向きを指定しているように見えて何も起きない」状態になっていた。

- **`cameraAzimuth` は `Double?` で、nil は「まだ決めていない」**（0 は真北を向いている、という別の意味を持つ）。地図タップの即時登録は向きを聞かずに地点を作るので、既定 0 のままだと一覧の順光・逆光ラベルが決めてもいない値を根拠に並ぶ。`LightGeometry.illumination(cameraAzimuth:)` が nil を受けて `.cameraUnset` を返し、光の向きを語る画面はすべてここを通るので、**未設定を 0 に落とす `?? 0` を呼び出し側に書かないこと**（`SimulatorCanvas` は nil でカメラと画角の扇を描かない）。例外は 3D の視点（`viewAzimuth`）だけで、あちらは必ずどこかから見る必要があるため nil でも 0 から始める。ただし `InteractiveSimulatorView` はその 0° を「まだ回していない」間は順光・逆光の根拠にしない（`hasRotatedView`）。実際に回して探し始めて初めて、その向きを「この向きをカメラ向きに」で決めさせる
- `Train3DScene` は `PerspectiveCamera` を自前で持ち、`viewAzimuth` / `viewPitch`（Binding）から球面座標でカメラ位置を決める。**`.realityViewCameraControls` は使わない** — 視点の方位を読み取れないため、これに任せた時点でアプリ側が「どちらから見ているか」を知る手段を失う
- `viewAzimuth` は「カメラが向いている方位」。カメラ自体は反対側（`viewAzimuth + 180`）に立つ。俯瞰図の `drawCamera` と同じ約束にしてある
- ドラッグ開始時の値を `dragOrigin` に退避すること。`DragGesture.translation` は開始点からの累積なので、退避しないと回転が加速する
- 被写体との距離（`orbitRadius`）はピンチ（`MagnificationGesture`）で変えられる。既定値は被写体が主役に見える距離まで詰めてあり、`DragGesture` の回転と `.simultaneously(with:)` で同時に効かせている。倍率も開始点からの累積なので `zoomOrigin` に退避すること（`dragOrigin` と同じ理由）。範囲は `orbitRadiusRange` で被写体に潜り込んだり豆粒になったりしないようクランプする
- **地点への保存は明示ボタンに分ける。** 覗き回しただけで登録値が変わると、現地で実測したカメラ向きが失われる（進行方向はスライダーや地図の操作で即保存するが、あれは向きを決める操作そのものだから。3D の回転は「覗き回す」操作なので、同じ扱いにすると意図せず上書きされる）
- 焦点距離（24〜200mm）は水平画角として 3D と俯瞰図の扇の両方に渡す。`PerspectiveCamera` の `fieldOfViewOrientation` は `.horizontal` に固定すること（既定の縦基準では同じ「50mm」でも 3D の方が狭く写る）。**画角だけを狭めてはいけない** — 200mm では車体の一部が画面いっぱいになるだけで光の当たり方が読めなくなるので、距離もレンズに合わせて伸縮させ（`Train3DScene.lensDistanceScale`）、望遠に替えたら後ろへ下がる＝同じ大きさで撮る、という実際の撮影と同じ扱いにする。レンズの違いは圧縮効果として出る。焦点距離は**地点に保存しない**（レンズは現地で持ち替えるもので、地点の属性ではない）
- 角度の比較には `LightGeometry.angularDifference` を使う。359° と 1° の差は 2° であって 358° ではない。3D は何周でも回せるので、素朴な減算では「変更あり」の判定が壊れる
- `CLLocationCoordinate2D.offset(bearing:meters:)`（`Extensions.swift`）で方位＋距離から座標を算出し、地図上の被写体軸・太陽方位のラインを描画

### iPad は 1 カラムに上限幅を付ける

iPad も対象（`TARGETED_DEVICE_FAMILY = "1,2"`）。画面幅をそのまま使うと、**正方形で描く俯瞰図
（`SimulatorCanvas` の `aspectRatio(1)`）が画面からはみ出し**、3D と地図は横に間延びする。
`Layout.contentMaxWidth`（`Extensions.swift`、560pt）を 1 カラムの中身に掛けて防ぐ。iPhone は
最も広い端末でも 440pt 程度なので、この値に掛からない（＝iPhone の見た目は変わらない）。

下部固定の操作バー（`InteractiveSimulatorView.playbackBar`）は**中身だけを絞り、背景（`.regularMaterial`）は
画面の端まで伸ばす**こと。背景ごと絞ると、画面の途中で切れた帯に見える。

### Notes
- `PBXFileSystemSynchronizedRootGroup` を使用しているため、`SunPosWeather/` 以下にファイルを追加するだけでターゲットに自動取り込みされる（`project.pbxproj` の手動編集不要）
- SourceKit が「Cannot find type in scope」を出すことがあるが、これはサブディレクトリ間のクロス参照を SourceKit が単独解決できないだけであり、`xcodebuild` ではエラーにならない
- RealityKit の `Entity` は MainActor 分離。**テストにも `@MainActor` を付けること**。付け忘れるとアサーションではなくテストホストごとクラッシュし、`Failed to launch app ... server died` という原因の分かりにくい失敗になる
- `RealityView` の `update` クロージャ内で書き込み直後の `@State` を読まないこと。そのフレームでは古い値のままなので、クロージャに渡ってくる値か `.onChange` から駆動する（ジャンル切替 3D モデルが更新されない不具合の原因だった）
- テキストに `.link` 属性（ハッシュタグ等）が付いていると `.textSelection(.enabled)` は長押しを奪われて効かない。選択・コピーが要る画面は `UIViewRepresentable` で `UITextView` を包むこと
- 任意データ（稜線値など）に依存する新しいトグル・コントロールはデータが無くても**隠さず非活性表示**にする。隠すと機能が存在すること自体をシミュレータで確認できなくなる
- 地点登録は「地図タップ → 保存」の即時作成のみ（`SpotMapView.quickSave`）。保存対象は `SpotConditionCard` がタップ直後に作る未登録の仮 spot（`previewSpot`、`modelContext` 未登録）そのものなので、`InteractiveSimulatorView` で探索した進行方向や取得済みの予報もそのまま引き継がれる。名前はカードの見出しをタップして保存前から付けられ、付けていなければ「地点N」で採番する（`quickSave` は `previewSpot` の名前が既定の「地点プレビュー」のときだけ採番する）。ジャンルは `railway` 固定で作られ、後から `InteractiveSimulatorView` で変更する。週間予報の帯（`WeeklyForecastStrip`）はカードと詳細画面の両方に出し、どちらでもチップで日付を切り替えられる。**`previewSpot` は既存インスタンスがあれば必ず再利用する**こと（`previewSpot ?? ShootingSpot(...)`）。`.task(id: preview.id)` は `id` が変わらなくても、詳細画面へ push → pop して `SpotConditionCard` が再表示されるたびに再実行されるため、無条件に作り直すと `InteractiveSimulatorView` で設定した進行方向がそのたびに消える（実機で再現確認済み）
- 地図のカードは、大きさを `safeAreaPadding` で地図の余白として渡す。重ねるだけだと地図の中心がカードの裏に入り、地点と太陽の線が見えなくなる（1.2 の TestFlight で指摘）。地図をタップしたら縮尺を変えずにその地点を見えている範囲の中央へ寄せ、太陽の線の長さは縮尺によらず画面上で 130pt にし、カードが高くて収まらないときは見えている高さに合わせて縮める（`sunRayMeters`）。週間予報・気象庁の発表予報の欄は高さがあるので、カードでは閉じて始め、開閉の状態を覚える。横長で高さが足りない画面（iPhone の横向きなど）ではカードを右に置き、縦では地図に `minimumMapHeight` を必ず残して、入りきらない分はカードの中でスクロールさせる。置き場所ごとにカードを書き分けない（回転でカードが作り直され、探索中の進行方向が消える）
- **文言は日本語を原文にして `Localizable.xcstrings` に英訳を持つ**（`developmentRegion = ja`、権限文言は `InfoPlist.xcstrings`）。`Text("…")` などのリテラルは自動で対象になるが、**`String` を返すラベル（`LightGeometry` / `SunConditionCalculator` / `SpotGenre` の `label` など）は `String(localized:)` で包むこと** — 包まないと英語環境でも日本語のまま出る。語をつなぐときは部品を連結せず文全体を 1 キーにする（語順が言語で変わる）。日付は `DateFormatter.dateFormat` や `ja_JP` 固定をやめ、`Date.FormatStyle` / `shortMonthSymbols` で端末の言語に従わせる。時刻も `"%02d:%02d"` で組まず `Date.shortTime(in:)` を通す（英語の 12 時間制と混ざると同じ画面に「16:49」と「4:49 PM」が並ぶ）。長さは `Double.lengthText()`（影・高さ、米英はフィート）/ `distanceText()`（視程、米国はマイル）で出し、`" m"` を文字列に埋め込まない。テストは日本語の文言を検証しているので `-testLanguage ja -testRegion JP` 付きで走らせる（CI も同じ）
- **日付・時刻は地点の現地タイムゾーンで数える**（`ShootingSpot.timeZoneIdentifier` → `spot.timeZone` / `spot.calendar`）。値は `MKReverseGeocodingRequest` で引き（`TimeZoneLookup`）、nil の間は端末のタイムゾーンで代用する。旧地点は地図での選択・統合画面を開いたときに埋まる。`SolarCalculator.sunTimes` / `goldenHourWindows` / `dayTrack` の `timeZone` にデフォルトは付けていない（端末基準で「その日」を区切ると、時差のある地点で前日の日の入りを拾う）。**新しく日付・時刻を扱うときに `Calendar.current` や `formatted(date:time:)` を直接使わないこと**。`RidgeCaptureView` だけは現在地で使う画面なので `.current` のままでよい
- 月・月齢は**一切計算していない**。太陽が地平線下にあるときも、地図やシミュレーター図が示しているのは「太陽の方位」であって月ではない。月アイコンを使うと誤読されるため `sun.horizon` 系で統一してある
- 地形の遮蔽は `ShootingSpot.sunriseRidgeElevation` / `sunsetRidgeElevation`（稜線の仰角、度）で扱う。`SolarCalculator.sunTimes(..., sunriseRidge:sunsetRidge:)` がしきい値をこの値に差し替え、`LightGeometry.isOccludedByRidge` が日中の任意時刻へ同じ値を広げる（詳細は上記「稜線遮蔽は日中にも効く」）。**0 は「遮蔽なし」**で従来の幾何学的地平線（-0.833°）に落ちる。日の出側と日の入り側を別に持つのは、西に山・東は開けた谷という地点がありふれていて、1 つの値を両方に効かせると日の入りの嘘を日の出の嘘に付け替えるだけになるため。方位別のプロファイル（＝日中に一度隠れてまた出る地点）は未対応。値は `InteractiveSimulatorView` の稜線欄で、`RidgeEstimateButton`（`TerrainElevationService` による自動推定）か、その下の「稜線の微調整」アコーディオン内のステッパーで入れる。推定は既存値をそのまま上書きするだけで別枠の「確定値」は持たない。

#### 稜線をカメラで取る（`RidgeCaptureView`）

トップの「稜線」タブ。カメラ映像にその日の太陽の軌道を重ね、軌道が稜線と交わるところを
タップすると、時刻がその点にプロットされる。

- **地点の登録を前提にしない。** 現在地（`CLLocationUpdate.liveUpdates()` の最初の測位）と
  その日の軌道だけで答えは出る。**結果も地点に保存しない** — 保存先を持たせると「どの地点の
  稜線か」を選ばせることになり、登録を挟まない利点が消える。地点に残したい場合は、表示された
  仰角を `InteractiveSimulatorView` の「稜線の微調整」へ手で入れる
- **稜線をなぞらせない・エッジ検出もしない。** 欲しいのは交点 1 点の仰角だけで、稜線の形は
  日の出側・日の入り側それぞれ 1 つの時刻を出すには要らない。逆光でつぶれ雲や霞で切れる
  自動抽出を下書きに使っても、実装がもう 1 つ増えるだけ
- ARKit の `.gravityAndHeading` はワールドを `SunLightTransform` と同じ **X+=東 / Y+=上 /
  Z+=南** に揃える。方位↔ワールド方向の変換は 3D シーンと共有すること
  （画面座標→方向は `ARView.ray(through:)`、その逆変換は `SunLightTransform.azimuthElevation(from:)`）
- **使うのはタップ位置の仰角ではなく軌道側の仰角。** 交点は定義上かならず軌道に乗るので、
  タップは横方向だけ合っていればよい
- **表示する時刻は `SolarCalculator.sunTimes` から取る。** タップした軌道点の時刻をそのまま
  出すと、同じ稜線の日の入りをこの画面と地点詳細で別の値で呼ぶことになる
- 方位の誤差はそのまま時刻の誤差になる（低い太陽では方位変化が 8°/h 前後なので、5° の
  ずれ ＝ 35 分）。「太陽で補正」で画面上の太陽をタップし、計算値との差をオフセットに持つ。
  オフセットは画面を開いている間だけ持つ（磁気の乱れは立ち位置ごとに違う）
- **AR はシミュレータで動かないので実機で確認すること**（非対応端末では `ContentUnavailableView`）
