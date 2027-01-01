# 光線シミュレーションの技術詳細

このアプリが「太陽の位置」から「光の当たり方の絵」までをどう導いているかを記録する。

役割分担: 守るべき約束は `CLAUDE.md`、その理由は `docs/design-notes.md`、進捗と判断の経緯は `ROADMAP.md`、**算出方法そのもの**がこのファイル。

処理は 4 段に分かれる。

```
1. 天文計算    緯度経度・日時 → 太陽の方位角・仰角          SolarCalculator
2. 光線幾何    方位角・仰角・雲量 → 入射区分・影・光の強さ   LightGeometry
3a. 2D 描画    幾何 → 俯瞰図（Canvas の 2 次元座標）        SimulatorCanvas
3b. 3D 描画    幾何 → RealityKit のワールド座標とライト     SunLightTransform
4. 色          仰角・雲量 → 空の色                          SkyPalette
```

---

## 1. 太陽位置の算出（`SolarCalculator`）

NOAA General Solar Position Calculations を実装している。入力は日時（内部で UTC に変換）と緯度経度、出力は方位角（真北 0°・時計回り）と仰角（地平線 0°・天頂 90°）。

### 手順

**1. ユリウス日への変換**

グレゴリオ暦の年月日からユリウス日番号 `jdn` を整数演算で求め、UTC の時刻を加えて `jd` を得る。`- 0.5` はユリウス日が正午起点であるための補正。

```swift
let jd = jdn + hourUTC / 24.0 - 0.5
let jc = (jd - 2451545.0) / 36525.0   // J2000.0 からのユリウス世紀
```

以降のすべての多項式が `jc` の関数になる。

**2. 太陽の黄経**

平均黄経 `L0`、平均近点離角 `M`、中心差 `C` から真黄経を求め、章動と光行差を補正して見かけの黄経 `lambda` を得る。

```swift
let L0 = (280.46646 + jc * (36000.76983 + jc * 0.0003032)) % 360
let mSun = 357.52911 + jc * (35999.05029 - 0.0001537 * jc)
let C = sin(M)·(1.914602 - …) + sin(2M)·(0.019993 - …) + sin(3M)·0.000289
let lambda = (L0 + C) - 0.00569 - 0.00478 * sin(omega)
```

`omega = 125.04 - 1934.136 * jc` は月の昇交点黄経で、章動の主項に使う。

**3. 赤緯**

黄道傾斜角 `eps`（平均値 `eps0` に章動補正を加えたもの）と黄経から赤緯 `dec` を求める。

```
sin(dec) = sin(eps) · sin(lambda)
```

**4. 均時差と時角**

均時差 `eqTime`（分）は、真太陽時と平均太陽時のずれ。地球の公転軌道が楕円であること（離心率 `ecc`）と自転軸が傾いていること（`y = tan²(eps/2)`）の両方から生じる。

```swift
let tst = (hourUTC * 60 + eqTime + longitude * 4) % 1440   // 真太陽時（分）
var ha = tst / 4 - 180                                      // 時角（度）
```

`longitude * 4` は経度 1° = 4 分の換算。時角は正午を 0° として西向きに正。

**5. 天頂角と仰角**

球面三角法の余弦定理を緯度 `lat`・赤緯 `dec`・時角 `ha` に適用する。

```
cos(zenith) = sin(lat)·sin(dec) + cos(lat)·cos(dec)·cos(ha)
elevation = 90 - zenith
```

**6. 方位角**

```
cos(az) = (sin(lat)·cos(zenith) - sin(dec)) / (cos(lat)·sin(zenith))
```

`acos` は 0...180 しか返さないため、**時角の符号で午前・午後を判定して折り返す**。

```swift
azimuth = ha > 0 ? (rawAz + 180) % 360 : (540 - rawAz) % 360
```

`ha > 0` は午後（太陽が子午線を過ぎた側）。これを忘れると午前と午後で方位が鏡像になる。

`acos` / `asin` の引数は `max(-1, min(1, ...))` でクランプしてある。浮動小数の丸めで `1.0000000001` になると `NaN` が返り、以降の描画がすべて壊れるため。

### 精度と適用範囲

NOAA のアルゴリズムは仰角の誤差が概ね ±0.01° 程度。写真用途としては十分すぎる精度で、**大気差（屈折）の補正は入れていない**。地平線付近では実際の太陽は計算値より約 0.5° 高く見えるが、日の出・日の入りの判定側でしきい値として吸収している（後述）。

**任意の日付で計算できる。** 予報は 7 日先までしか無いが、太陽位置は年単位先でも正しい。風景・天体用途で必要なので、日付選択に上限を設けていない。その代わり雲量は `nil`（予報なし）として扱う（`docs/design-notes.md` 「予報の『無い』を 0 と混同しない」）。

---

## 2. 日の出・日の入りとゴールデンアワー

### 日の出・日の入り（`sunTimes`）

解析的に解かず、**数値的に求めている**。

1. その日の 0:00 から 24 時間を 10 分刻み（145 点）でサンプリングし、各時刻の仰角を計算する
2. しきい値 `-0.833°` を跨ぐ区間を検出する
3. その区間を**二分法で 12 回**詰める（`refineCrossing`）

10 分の区間を 12 回半分にするので、最終的な精度は 600 秒 / 2¹² ≈ 0.15 秒。

**しきい値 `-0.833°` の内訳:**

| 要素 | 値 |
|---|---|
| 大気差（地平線付近の屈折） | 約 -0.567° |
| 太陽の視半径（上端が地平線に接する） | 約 -0.267° |

合わせて -0.833°。太陽の**中心**がこの高さに来たとき、屈折を考慮すると上端が地平線に接して見える。

**白夜・極夜では `nil` を返す。** 一日中しきい値を跨がない場合、該当する方（日の出 / 日の入り）が検出されない。`SunTimes` の両プロパティが Optional なのはこのため。

**しきい値は稜線の仰角で差し替えられる。**

```swift
static func sunTimes(
  latitude:longitude:date:
  sunriseRidge: Double = 0, sunsetRidge: Double = 0
) -> SunTimes

private static func threshold(ridgeElevation: Double) -> Double {
  ridgeElevation > 0 ? ridgeElevation : sunriseSunsetElevation   // sunriseSunsetElevation = -0.833
}
```

`sunriseRidge` / `sunsetRidge` に地形の稜線仰角（度）を渡すと、二分法が探す交差点そのものが `-0.833°` から「稜線の高さ」に変わる。**0（既定値）は「遮蔽なし」で従来の幾何学的地平線に落ちる**ので、地形を考慮しない既存の呼び出しはそのまま動く。日の出側・日の入り側を別の引数にしてあるのは、太陽が子午線のどちら側にあるかで隠す山が変わる（西に山・東は開けた谷、という地点がありふれている）ため。稜線の高さそのものの求め方は §9 を参照。

### ゴールデンアワー（`goldenHourWindows`）

同じ 10 分刻みの走査で、仰角が指定した範囲に入っている連続区間を `DateInterval` の配列として返す。

```swift
static func goldenHourWindows(
  latitude:longitude:date:
  minElevation: Double = 0, maxElevation: Double = 20
) -> [DateInterval]
```

**上下限が引数になっているのが要点。** 既定は 0...20°（ゴールデンアワー）だが、**負の仰角を渡せば薄明の窓も同じ関数で算出できる**。

- 市民薄明: -6...0°
- 航海薄明: -12...-6°
- 天文薄明: -18...-12°

配列で返すのは、高緯度では一日に窓が複数回できる（太陽が低い高度を長く這う）ため。

---

## 3. 光線幾何（`LightGeometry`）

太陽の方位角・仰角と、カメラの向き・雲量から、光の当たり方を導く。

**ここで返すのはすべて事実の分類であって、良し悪しの判定ではない。** 撮り鉄は順光を、ポートレートは逆光を求めるので、どの入射が「良い」かはジャンルによって正反対になる（`docs/design-notes.md` 「設計方針: スコアを持たない」）。

### 3.1 入射区分（8 分割）

カメラの向きを基準にした太陽の相対方位を求め、45° 刻みの 8 区分に丸める。

```swift
static func relativeBearing(cameraAzimuth: Double, sunAzimuth: Double) -> Double {
  let diff = (sunAzimuth - cameraAzimuth) % 360
  if diff > 180 { return diff - 360 }
  if diff < -180 { return diff + 360 }
  return diff
}
```

戻り値は -180...180 で、**正がカメラから見て右手側**。

区分の境界は絶対値で判定する:

| 相対方位の絶対値 | 区分 |
|---|---|
| < 22.5° | 逆光 `back` |
| < 67.5° | 半逆光 `backLeft` / `backRight` |
| < 112.5° | サイド光 `sideLeft` / `sideRight` |
| < 157.5° | 半順光 `frontLeft` / `frontRight` |
| それ以上 | 順光 `front` |

**相対方位 0° が逆光**であることに注意。カメラが向いている先に太陽がある状態なので、被写体のカメラ向きの面は影になる。180°（太陽が背後）が順光。

### 3.2 角度の畳み込み

3D は何周でも回せるため、方位が 0...360 の外へ出ていく。

```swift
static func normalizedAzimuth(_ azimuth: Double) -> Double   // 0..<360 に畳む
static func angularDifference(_ lhs: Double, _ rhs: Double) -> Double  // 0...180
```

`angularDifference` は `min(diff, 360 - diff)` を返す。**359° と 1° の差は 2° であって 358° ではない。** 「登録値と違う向きで試しているか」の判定に使うので、素朴な減算だと 3D を一周させただけで「変更あり」になってしまう。

### 3.3 影の方位と長さ

影は太陽の真反対側へ伸びる。

```swift
static func shadowAzimuth(sunAzimuth: Double) -> Double {
  (sunAzimuth + 180) % 360
}
```

長さは被写体の高さを 1 としたときの比で表す。

```swift
static func shadowLengthRatio(sunElevation: Double, maxRatio: Double = 6) -> Double? {
  guard sunElevation > 0 else { return nil }
  return min(maxRatio, max(0, 1 / tan(sunElevation * .pi / 180)))
}
```

`1/tan(仰角)` は幾何そのもの。仰角 45° で比 1（影の長さ = 被写体の高さ）、仰角 10° で約 5.7。

**上限 6 で頭打ちにしている。** 仰角が 0 に近づくと影は無限に伸びるので、そのまま使うと描画が破綻する。地平線下（仰角 ≤ 0）は `nil` を返し、呼び出し側は影を描かない。

実寸のメートル表示に使う被写体の高さは `SpotGenre.subjectHeightMeters`（鉄道 4.1m / 飛行機 12m / **風景 nil** / その他 1.7m）。風景の被写体は山にも建物にもなり高さが地点ごとに違うため、代表値を置かず `nil` にしてある。

### 3.4 雲量による直射光の減衰

**光の強さに関わるすべての表現が、この一つの関数を通る。**

```swift
static func directSunFraction(cloudCover: Int?, isOccludedByRidge: Bool = false) -> Double {
  guard !isOccludedByRidge else { return 0 }
  guard let cloudCover else { return 1 }
  let ratio = Double(min(100, max(0, cloudCover))) / 100
  return max(0.08, 1 - ratio * 0.92)
}
```

`isOccludedByRidge`（§3.7）が true なら雲量計算より先に 0 を返す。稜線に隠れているときは雲が無くても直射光が無いため。

雲量 0% で 1.0、100% で 0.08。線形に落として下限で止める。100% でも 0 にしないのは、完全な曇天でも天空光として光は届くため。

**これを通るもの:**

- 俯瞰図の影の濃さ・光線の不透明度・被写体マーカーの明暗差（`SimulatorCanvas`）
- 3D の直射光の強度（`SunLightTransform.sunlightComponent`）
- 影の出方の分類（`shadowSharpness`）

表現ごとに別の係数を持たせると、同じ時刻の絵で「影は濃いのに面の明暗差が無い」といった食い違いが出る。**2D と 3D で同じ時刻の光の強さが違って見えたら、どちらが正しいのか読めなくなる。**

`nil`（予報なし）が 1 を返すのは「快晴と断定した」のではなく「減衰を仮定できない」という意味。呼び出し側は快晴の絵にせず、向きだけを描く（空は無彩色、影は輪郭だけ）。

### 3.5 影の出方の分類

```swift
static func shadowSharpness(cloudCover: Int?, isOccludedByRidge: Bool = false) -> ShadowSharpness {
  guard !isOccludedByRidge else { return .absent }
  guard cloudCover != nil else { return .unknown }
  switch directSunFraction(cloudCover: cloudCover) {
  case 0.6...: return .crisp     // 雲量 43% 以下
  case 0.2...: return .soft      // 雲量 87% 以下
  default: return .absent
  }
}
```

境界を `directSunFraction` 換算で定義しているので、減衰の式を変えれば分類も自動で追随する。

**描画の閾値もこれを使う。** 影を描くかどうかと、画面の文字が「影は出ない」と言うかどうかが別々の数値で決まっていると、絵と言葉が食い違う。

### 3.6 視程（雲量とは別の変数）

```swift
static func clarity(visibilityMeters: Double?) -> Clarity {
  switch visibilityMeters {
  case ..<1000:  return .fog          // 霧
  case ..<10000: return .haze         // もや
  case ..<20000: return .slightHaze
  default:       return .clear
  }
}
```

境界は気象通報の区分（霧 = 1km 未満、もや = 10km 未満）に合わせてある。

**雲は光の*強さ*を、視程は光の*届く距離*を決める。** 別々の変数なので `ShadowSharpness` には混ぜていない。快晴でも遠景が白く霞む日がある。

説明文が視程に言及するのは実際に遠景が失われる `haze` / `fog` のときだけ。抜けている日に毎回「遠景まで抜ける」と書いても情報にならず、霞んだ日の一言が埋もれる。

### 3.7 稜線による遮蔽

太陽が地平線上にあっても、周囲の山（稜線）に隠れて直射光が届かない時間帯がある。`sunTimes`（§2）は日の出・日の入りの**瞬間**にこの判定を使うが、`isOccludedByRidge` は同じ2値（東側・西側それぞれ1つの稜線仰角）を**一日の任意の時刻**へ広げたもの。

```swift
static func isOccludedByRidge(
  sunAzimuth: Double, sunElevation: Double, sunriseRidge: Double, sunsetRidge: Double
) -> Bool {
  let ridge = sunAzimuth < 180 ? sunriseRidge : sunsetRidge
  return ridge > 0 && sunElevation < ridge
}
```

**太陽の方位が真南（180°）より東か西かで、比較する稜線を切り替える。** 東半分にいる間（午前寄り）は日の出側の稜線、西半分（午後寄り）は日の入り側の稜線と比較する — `sunTimes` が日の出・日の入りそれぞれで別の `ridge` 引数を取るのと同じ考え方。仰角が稜線の高さを下回っていれば遮蔽されている。

これは `Illumination` の3番目の区分になる。

```swift
enum Illumination {
  case sunlit(Incidence)      // 太陽が地平線上・稜線より高い
  case belowHorizon           // 太陽が地平線下
  case occludedByRidge        // 太陽は地平線上だが稜線より低い（新設）
  case cameraUnset
}

static func illumination(
  cameraAzimuth: Double?, sunAzimuth: Double, sunElevation: Double,
  isOccludedByRidge: Bool = false
) -> Illumination {
  guard sunElevation > 0 else { return .belowHorizon }   // 地平線下の判定を先に
  guard !isOccludedByRidge else { return .occludedByRidge }
  guard let cameraAzimuth else { return .cameraUnset }
  return .sunlit(incidence(cameraAzimuth: cameraAzimuth, sunAzimuth: sunAzimuth))
}
```

**地平線下の判定を稜線判定より先に置く。** 太陽が出ていないことは、稜線の値やカメラ向きを知らなくても言えるため。

`occludedByRidge` は `belowHorizon` と同じく「影の話ができない」が、太陽の方位そのものは意味を持つ（あと何分で稜線に沈むか、といった話ができる）点で区別してある。

**この1つの判定関数に、光の強さに関わる表現をすべて通す**（§3.4 の `directSunFraction`、§3.5 の `shadowSharpness`、§6.1 の `sunlightComponent`、`SunConditionCalculator.incidenceWindows`）。雲量のときと同じ理由で、表現ごとに稜線判定を持たせると「俯瞰図では影が出るのに3Dでは出ない」といった食い違いが起きる。

**方位ごとに遮蔽の高さが変わる地点（特定方位だけを隠すビルなど）は表現できない。** 東半分・西半分をそれぞれ一律の仰角として扱う、山向けの粗い近似のまま。手前の尾根に一度隠れてまた出る（日照が複数区間に分かれる）地点にも対応していない — スカラー2個の設計では区間が1つしか作れない。

---

## 4. 2D 俯瞰図の座標変換（`SimulatorCanvas`）

真上から見た図。**中心は被写体**で、カメラはそこから離れた位置に描かれる（カメラを中心に据えると三者関係が潰れて順光・逆光が読めなくなる）。

### 方位角 → 画面座標

```swift
private func screenAngle(_ azimuth: Double) -> Double { (azimuth - 90) * .pi / 180 }

private func point(from center: CGPoint, azimuth: Double, distance: CGFloat) -> CGPoint {
  let a = screenAngle(azimuth)
  return CGPoint(x: center.x + distance * cos(a), y: center.y + distance * sin(a))
}
```

`- 90` は座標系の起点合わせ。方位角は北（画面の上）が 0° で時計回り、画面座標は右方向が 0° で（Y 軸が下向きなので）時計回り。北を上に持ってくるには 90° 引けばよい。

SwiftUI の Canvas は **Y 軸が下向き**なので、通常の数学座標と違って `sin` の符号反転が要らない。方位角の時計回りと画面の時計回りがそのまま一致する。

### 重ねている 4 つの手がかり

太陽マーカーを円周上で動かすだけでは変化が小さくて読めないため、次を重ねている。**どれか 1 つを外すと途端に読めなくなる。**

1. **空の色** — `SkyPalette.disc`（後述）
2. **被写体マーカーの明暗** — 暗部で全体を塗り、太陽側の半円を明部で重ねる

   ```swift
   let a = Angle(radians: screenAngle(sunAzimuth))
   lit.addArc(center: center, radius: r,
              startAngle: a - .degrees(90), endAngle: a + .degrees(90), clockwise: false)
   ```

   明暗の色は `directness`（= `directSunFraction`）で中間色 `flat` へ補間する。曇天では両者が同じ色に収束し、コントラストが消える。

3. **影** — 根元が被写体幅、先端がすぼまる台形。長さは `shadowLengthRatio` から

   ```swift
   let length = min(radius * 0.92, subjectR * CGFloat(ratio) * 1.4)
   ```

   円盤からはみ出さないよう半径でクランプする。`sharpness == .absent` なら描かない。雲量が `nil` なら塗らずに破線の輪郭だけを描く（向きと長さは太陽の位置だけで決まるが、影が出るかは雲しだいなので）

4. **平行光線** — 太陽から被写体へ向かう矢印つきの線

   ```swift
   let a = screenAngle(sunAzimuth)
   let travel = CGVector(dx: -cos(a), dy: -sin(a))          // 光の進行方向
   let perpendicular = CGVector(dx: -sin(a), dy: cos(a))    // 直交方向（本数のオフセット用）
   ```

   `sharpness` で本数が変わる: `crisp` は 3 本（全画面）、`soft` は 1 本の破線、`absent` は描かない。**厚い雲の下には向きを持った光線が無い。**

### 描画の詳細度

同じ図を一覧行の 40pt サムネイルから全画面まで使い回すため、**得られた半径で要素を出し分ける**。

| Detail | 条件 | 描くもの |
|---|---|---|
| `thumbnail` | 半径 < 26 | 空・被写体の明暗・影・軸線 |
| `standard` | 半径 ≥ 26 | ＋ カメラと画角の扇・光線 |
| `full` | `style == .full` | ＋ 方位ラベル・仰角・入射区分のキャプション |

サイズはすべて半径比で決める（`subjectRadius = radius * 0.17` など）。固定値を混ぜるとサムネイルで破綻する。

---

## 5. 3D のワールド座標（`SunLightTransform`）

### 5.1 座標系: 北は Z− である

**`X+ = 東`、`Y+ = 上`、`Z+ = 南`。** 北を Z+ に置いてはいけない。

RealityKit は右手系で、観察者の右手方向は「前方 × 上」の外積で決まる。

```
Z+ = 北: (0,0,1) × (0,1,0) = (-1,0,0) = 西   ← 東西が鏡像
Z+ = 南: (0,0,-1) × (0,1,0) = (1,0,0) = 東   ← 正しい
```

**この誤りは気付きにくい。** 方位マーカーも被写体も太陽光もすべて同じ変換を共有するため、間違っていても内部的には一貫して見え、「N と書かれた方を列車が向く」ことだけは合っている。実際に一度作り込んでから発覚した（`ROADMAP.md` 参照）。`TrainSceneBuilderTests.northIsNegativeZSoThatEastIsOnTheRight` で座標系そのものを固定してある。

### 5.2 方位角・仰角 → 方向ベクトル

```swift
static func worldDirection(azimuth: Double, elevation: Double) -> SIMD3<Float> {
  SIMD3<Float>(
     sin(az) * cos(el),   // X: 東成分
     sin(el),             // Y: 上成分
    -cos(az) * cos(el)    // Z: 北が負
  )
}
```

**3D 側で方位を扱うときは必ずここを通す。** カメラ位置もライトの向きも方位マーカーの配置も同じ関数を使う。各所で三角関数を書くと、北が Z+ か Z− かの取り違えが再発する。

### 5.3 回転はヨーとピッチの合成で作る

```swift
private static func rotation(azimuth: Double, elevation: Double) -> simd_quatf {
  let yaw = simd_quatf(angle: Float((180 - azimuth) * .pi / 180), axis: [0, 1, 0])
  let pitch = simd_quatf(angle: Float(-elevation * .pi / 180), axis: [1, 0, 0])
  return yaw * pitch
}
```

`180 - azimuth` は、ローカル +Z が南を向いている状態を基準にするため。方位 0°（北）はヨー 180° になる。

**`simd_quatf(from:to:)` を使ってはいけない。** 始点と終点が正反対のとき回転軸が定まらず、水平回転のはずが X 軸まわりの反転を返すことがある。北を Z− にしたことで**方位 0° がちょうどその正反対のケース**に当たる。最短回転に頼らず軸を明示して組む。

この罠は `TrainSceneBuilderTests.trackStaysUprightAtEveryAzimuth` が全方位 15° 刻みで `up.y > 0.999` を検証して防いでいる。

### 5.4 ライトの向き

`DirectionalLightComponent` は**ローカル −Z 方向へ光を放つ**。したがってローカル +Z が太陽のある方向を向くように回転させれば、光は自動的にその逆（地面向き）へ射す。

```swift
static func lightRotation(sunAzimuth: Double, sunElevation: Double) -> simd_quatf {
  rotation(azimuth: sunAzimuth, elevation: sunElevation)
}
```

太陽マーカー（白い球）はライトエンティティの**子**として +Z 側 5 単位の位置に置く。ライトの回転にそのまま追従するので、位置を別途計算する必要がない。

---

## 6. 3D のライティング（`Train3DScene` / `SunLightTransform`）

**直射光と天空光を分けてあるのが要点。** 分けていないと、時刻を変えても陰影が変わらない絵になる。

### 6.1 直射光

```swift
static func sunlightComponent(sunElevation: Double, cloudCover: Int?) -> DirectionalLightComponent {
  var light = DirectionalLightComponent()
  guard sunElevation > 0 else { light.intensity = 0; return light }

  let elevationFactor = Float(min(1, max(0.05, sin(sunElevation * .pi / 180) * 1.5)))
  let cloudFactor = Float(LightGeometry.directSunFraction(cloudCover: cloudCover))
  light.intensity = 14000 * elevationFactor * cloudFactor * (cloudCover == nil ? 0.5 : 1)
  light.color = cloudCover == nil ? .white : sunlightColor(sunElevation: sunElevation)
  return light
}
```

- `elevationFactor` — 低い太陽は大気を長く通るぶん弱くなる。`sin(仰角) * 1.5` を 1 で頭打ちにするので、仰角 42° 以上はフルの明るさ
- `cloudFactor` — **2D 側とまったく同じ `directSunFraction`**。ここを別式にすると同じ時刻の光の強さが 2D と 3D で食い違う
- **`DirectionalLightComponent.Shadow` を必ず付ける。** 地面に落ちる影が「どちらから光が当たっているか」の主要な手がかり

色温度は仰角で橙に寄せる:

```swift
let warmth = min(1, max(0, (20 - sunElevation) / 20))
return .init(red: 1.0, green: 1.0 - 0.42 * warmth, blue: 1.0 - 0.72 * warmth, alpha: 1)
```

仰角 20° 以上で白、0° で最も橙。青成分を最も強く落とすので、低い太陽ほど暖色になる。

### 6.2 天空光

```swift
static func skylightComponent(sunElevation: Double, cloudCover: Int?) -> DirectionalLightComponent {
  var light = DirectionalLightComponent()
  let dayFactor = Float(min(1, max(0, (sunElevation + 6) / 12)))
  let cloudBoost = 1 + Float(cloudCover ?? (sunElevation > 0 ? 50 : 0)) / 100 * 1.2
  light.intensity = (200 + 1400 * dayFactor) * cloudBoost
  light.color = sunElevation > 0
    ? .init(white: 0.9, alpha: 1)
    : .init(red: 0.55, green: 0.62, blue: 0.9, alpha: 1)   // 夜は青く
  return light
}
```

- **真上から当てる**（`skylightRotation()` = 仰角 90°）。方向を持たせると太陽が作る影と競合して、時刻を変えても陰影が変わらなくなる
- `dayFactor` は市民薄明（-6°）から日の出にかけて立ち上がる
- `cloudBoost` は**雲が多いほど強くする**。曇天は空全体が光源になるため
- 雲量が `nil` の日中は直射光を半分・白にし、天空光を快晴と曇天の中間にする。影が薄くなり、向きは分かるが濃さまでは言い切らない絵になる

### 6.3 二つを分ける理由

仰角 45°（`elevationFactor` = 1、`dayFactor` = 1）で固定したときの強度:

| 雲量 | 直射光 | 天空光 | 見え方 |
|---|---|---|---|
| 0% | 14000 | 1600 | 濃くはっきりした影 |
| 50% | 7560 | 2560 | 影が薄れる |
| 100% | 1120 | 3520 | 影が出ない・全体が均一に明るい |

直射が落ちた分を天空光が拾うので、**曇天でも被写体は暗くならないが影は消える**。実際の曇りの見え方と一致する。

直射光を天空光より一桁強く取っているのは、強度差が小さいと「どちらから光が当たっているか」が読めなくなるため。

### 6.4 カメラ

`.realityViewCameraControls(.orbit)` は**使わない**。視点の方位を読み取れず、アプリ側が「どちらから見ているか」を知る手段を失うため。`PerspectiveCamera` を自前で持ち、球面座標で位置を決める。

```swift
private var cameraPosition: SIMD3<Float> {
  SunLightTransform.worldDirection(
    azimuth: viewAzimuth + 180,
    elevation: max(5, min(85, viewPitch))
  ) * Float(orbitRadius)
}
```

**`viewAzimuth` は「カメラが向いている方位」なので、カメラ自体は反対側（`+ 180`）に立つ。** 北を向いて撮るならカメラは被写体の南にいる。俯瞰図の `drawCamera` が `cameraAzimuth + 180` の位置にカメラを描くのと同じ約束にしてある。

ピッチは 5...85° にクランプする。真上（90°）を通過させると `look(at:from:upVector:)` の up ベクトルが視線と平行になり、カメラの姿勢が定まらない。

ドラッグ操作は開始時の値を `dragOrigin` に退避してから適用する。`DragGesture.translation` は開始点からの累積なので、退避しないと回転が加速していく。

---

## 7. 被写体のスケール（`TrainSceneBuilder`）

**シーンは無次元。** 実寸ではない（列車の長さ 1.0 単位、地面 6 単位）。ジャンル別に実寸で作ると山（数百 m）が地面に載らないため。

代わりに**被写体の全高を全ジャンルで `subjectHeight = 0.4` に揃える。**

揃える理由は影。`shadowLengthRatio` は被写体高さの倍数（最大 6 倍）を返すため、高さがジャンルごとに違うと同じ仰角でも影の伸び方が変わり、「低い太陽ほど影が長い」という読みが壊れる。0.4 × 6 = 2.4 は地面の半径 3 に収まる。

| ジャンル | 最も高い部分 | 高さ |
|---|---|---|
| 鉄道 | 屋根 `roof` | 0.395 |
| 飛行機 | 垂直尾翼 `verticalFin` | 0.39 |
| 風景 | 主峰 `mainPeak` | 0.4 |
| その他 | 頭 `head` | 0.38 |

実寸（メートル）は `SpotGenre.subjectHeightMeters` が**別に**持ち、見た目とは切り離す。

### 回転の適用対象

`SunLightTransform.subjectRotation` を適用するのは `trackName`（= `"track"`）のエンティティ。鉄道なら軌道一式（道床・枕木・レール・列車）、飛行機なら滑走路と機体をまとめて指す。**列車だけ・機体だけを回すと、レールや滑走路が南北に固定されたまま被写体だけが向きを変える。**

**風景はこのエンティティを作らない。** 軸の概念が無い（`subjectAxisLabel == nil`）ジャンルには向ける方位が存在しないので、回せる入れ物を置かないことで構造として表す。

このため `Train3DScene` の update は、被写体の回転とライトの更新を**別々の分岐**にする必要がある。1 つの `guard` にまとめると、風景で `return` に落ちて太陽も空も動かないシーンになる。

---

## 8. 空の色（`SkyPalette`）

太陽仰角と雲量から色を引く。俯瞰図の円盤と 3D の背景グラデーションで共有する。

### 仰角による段

段の切れ目は薄明の区分に揃えてある。

| 仰角 | 状態 | 円盤の色 |
|---|---|---|
| < -18° | 夜 | 濃紺 (0.05, 0.06, 0.13) |
| < -12° | 天文薄明 | (0.07, 0.09, 0.20) |
| < -6° | 航海薄明 | (0.10, 0.13, 0.28) |
| < 0° | 市民薄明 | (0.20, 0.24, 0.45) |
| < 5° | 日の出直後 | 橙 (0.98, 0.78, 0.55) |
| < 20° | ゴールデンタイム | (1.0, 0.88, 0.68) |
| < 45° | 日中 | (0.86, 0.92, 0.98) |
| それ以上 | 高い太陽 | (0.78, 0.88, 0.98) |

### 雲量の適用

```swift
static func overcast(_ base: SkyColor, cloudCover: Int?) -> SkyColor {
  guard let cloudCover else { return base }        // 夜と薄明だけ（日中の nil は先に無彩色へ分ける）
  let cover = Double(cloudCover) / 100
  let luminance = 0.299 * base.red + 0.587 * base.green + 0.114 * base.blue
  let desaturated = blend(base, toward: gray(luminance), amount: cover * 0.85)
  return desaturated * (1 - cover * 0.18)
}
```

輝度は ITU-R BT.601 の係数で求める。**彩度を落として灰色へ寄せ、あわせてわずかに暗くする**（係数 0.18）。雲は色を奪うが明るさまでは奪いきらない — 曇天の日中は暗いが真っ暗ではない。

**曇天でゴールデンタイムの橙が出ているのは嘘。** これを入れる前は、雲量を変えても絵が変わらないという問題が空の色にも残っていた。

3D の背景グラデーションにはもう一段ある:

```swift
let flattening = cover * 0.7
return base.map { blend($0, toward: average, amount: flattening) }
```

**曇るほど天頂と地平の色差そのものを縮める。** 快晴の空は上下で色が大きく違うが、曇天は一様な灰色になる。

`nil`（雲量が分からない）の日中は、`disc` も `backgroundColors` も明るい無彩色を返す（`isUnknownDaylight`）。青空や夕焼けの色では晴れて見え、曇天の暗い灰色では曇りと決めつけるため。太陽が地平線下の暗さは雲量によらないので、夜と薄明の色はそのまま使う。

---

## 9. 稜線標高の自動推定（`TerrainElevationService`）

§3.7 の `sunriseRidge` / `sunsetRidge` を手動で見た目測する代わりに、公開の地形標高 API から自動推定する。Apple のフレームワークには任意地点の標高を取る API が無いため、Open Topo Data（SRTM90m、API キー不要）を使う。サードパーティの無料公開インスタンスなので不安定・低速なことがあり、**失敗しても呼び出し側の既存値は変えない**。

### 9.1 サンプリング

太陽が実際に昇り沈みする方位は季節で振れる（東京で夏至 60° 付近〜冬至 120° 付近）ため、正東・正西それぞれを中心に ±20° の3方位 × 5距離をサンプルする。

```swift
private static let sampleDistancesMeters: [Double] = [1_000, 3_000, 8_000, 20_000, 40_000]
private static let sunriseAzimuths: [Double] = [70, 90, 110]
private static let sunsetAzimuths: [Double] = [250, 270, 290]
```

方位と距離から緯度経度を求めるのに大円航法の公式（Extensions.swift の `offset(bearing:meters:)`）を使う。

```swift
func offset(bearing degrees: Double, meters: Double) -> CLLocationCoordinate2D {
  let R = 6_371_000.0                       // 地球の平均半径
  let d = meters / R                        // 角距離（ラジアン）
  let lat2 = asin(sin(lat1) * cos(d) + cos(lat1) * sin(d) * cos(bearing))
  let lon2 = lon1 + atan2(sin(bearing) * sin(d) * cos(lat1), cos(d) - sin(lat1) * sin(lat2))
  ...
}
```

3方位 × 5距離 = 15点に地点そのもの（標高の基準点）を加えた 16 点を、Open Topo Data の一括問い合わせ（`locations=lat,lng|lat,lng|...`、1リクエストで最大100点まで対応）で1回のリクエストにまとめる。応答順は要求順と一致する前提で、件数が合わなければ `ElevationError.invalidResponse`。

### 9.2 遮蔽角の計算

地点からサンプル点を見上げる角度を三角関数で求め、その側で最大のものを「稜線」とする。

```swift
static func maxBlockingAngle(originElevation: Double, sampleElevations: [Double?]) -> Double {
  var maxAngle = 0.0
  for (index, elevation) in sampleElevations.enumerated() {
    guard let elevation else { continue }               // 標高が取れなかった点は除外
    let distance = sampleDistancesMeters[index % sampleDistancesMeters.count]
    let angle = atan2(elevation - originElevation, distance) * 180 / .pi
    maxAngle = max(maxAngle, angle)
  }
  return max(0, maxAngle)                                 // 谷（負の角度）は「遮蔽なし」に丸める
}
```

`atan2(標高差, 水平距離)` は「その点を見上げる仰角」そのもの。地球の曲率・大気差は補正していない（対象距離が最大 40km で、稜線判定に必要な精度に対しては誤差が無視できる）。

**近い低い丘が遠い高い山に勝つことがある。** 見かけの仰角は標高差だけでなく距離にも依存するため、`maxBlockingAngle` は5距離すべてを見て最大値を採る（1点だけでは近くの丘に隠れた奥の山を見落とす／逆に近くの丘を見逃す）。

**負の角度（サンプル点が地点より低い）は 0 に丸める。** 谷に向かってサンプルしても「マイナスの遮蔽」という概念は無く、遮蔽が無いことと同じ扱いでよい。

### 9.3 失敗モード

- **標高 API 自体の不達・応答不整合** → `ElevationError.invalidResponse`。既存の稜線値は変更されない
- **地点そのものの標高が取れない**（SRTM は南北緯60度付近より極寄りを未収録）→ 基準点が無いと角度を計算できないため `invalidResponse`
- **一部のサンプル点だけ標高が取れない** → その点だけ除外して残りで計算を続ける（`missingElevationSamplesAreSkipped`）。全点が欠測なら遮蔽なし（0°）を返す

### 9.4 精度の限界

- `ShootingSpot` が東側・西側それぞれ1つの仰角しか持たない設計に合わせた**粗い推定**であり、精密な地形プロファイルではない
- 3方位・5距離という格子の外にある鋭い尾根や、木立・建物のような SRTM の解像度（約90m）以下の遮蔽物は拾えない
- 推定値は既存の手動スライダーへそのまま流し込むだけで、別枠の「確定値」にはしない（`RidgeEstimateButton`）。現地で見た印象と違えば上書きできる

---

## 検証で固定してあること

数値や座標系の誤りは目で見て気付けないものが多いため、テストで固定してある。

| テスト | 何を守るか |
|---|---|
| `northIsNegativeZSoThatEastIsOnTheRight` | 3D の座標系そのもの。東西の鏡像を検出する |
| `trackStaysUprightAtEveryAzimuth` | 全方位で上下が反転しないこと（`simd_quatf(from:to:)` の罠） |
| `sunRisesInTheEastAndClimbsUpward` | 方位・仰角 → 方向ベクトルの符号 |
| `everyGenreKeepsTheSameSubjectHeight` | ジャンル間で被写体の高さが揃うこと（影の伸び方の一貫性） |
| `sharpnessBoundariesMatchDirectSunFraction` | 影の分類と減衰式が同じ数値で動くこと |
| `shadowAtFortyFiveDegreesEqualsSubjectHeight` | 影長比 = 1/tan の幾何 |
| `summerSolsticeHasLongDaylight` / `winterSolsticeHasShortDaylight` | 太陽位置計算の妥当性（夏至と冬至の日長） |
| `occludedByRidgeHasNoDirectLight` / `occludedByRidgeIsDistinctFromBelowHorizon` | 稜線遮蔽が `belowHorizon` と別区分で、直射光が無いこと |
| `lowSunIsOccludedByRidgeOnItsOwnSide` / `sunAboveRidgeCrestIsNotOccluded` / `zeroRidgeElevationMeansNoOcclusion` | `isOccludedByRidge` の境界条件（東西の切り替え、0 は遮蔽なし） |
| `closerLowerHillCanBeatFartherTallerMountain` / `lowerTerrainDoesNotProduceNegativeAngle` | `TerrainElevationService.maxBlockingAngle` の幾何（近い丘と遠い山、谷の丸め） |
| `missingElevationSamplesAreSkipped` / `allMissingElevationSamplesYieldNoOcclusion` | 標高 API の欠測点の扱い |

雲量による見え方の違いは実機では確かめにくい（その日の予報に曇天の時刻が無ければ晴れの絵しか出ない）。`SimulatorCanvas.swift` 末尾の `#Preview「雲量による見え方の違い」` に 0 / 40 / 70 / 100 / 予報なし を並べてあるので、描画を変えたらそこで確認する。

3D の見た目は `.claude/skills/run-app/SKILL.md` の手順でシミュレータに描画して確認する。

---

## 実装していないこと

- **大気差の補正** — 太陽位置そのものには入れていない。日の出・日の入りのしきい値 `-0.833°` としてのみ考慮している
- **方位別の地形プロファイル** — 稜線遮蔽（§3.7・§9）は東側・西側それぞれ1つの仰角しか持たない粗い近似。特定方位だけを隠すビル1棟のような遮蔽や、手前の尾根に一度隠れてまた出る（日照が複数区間に分かれる）地点は表現できない
- **月・月齢** — 一切計算していない。太陽が地平線下にあるときも、図が示しているのは「太陽の方位」であって月ではない。誤読を避けるためアイコンは `sun.horizon` 系で統一してある
- **焦点距離** — 俯瞰図の画角の扇は左右 20° 固定、3D のカメラは `fieldOfViewInDegrees = 50`（約 43mm 相当）で固定。焦点距離連動はロードマップ D-2 後半として未着手
