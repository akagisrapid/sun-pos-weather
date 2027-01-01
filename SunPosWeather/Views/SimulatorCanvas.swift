import MapKit
import SwiftUI

// MARK: - Simulator Canvas

/// 撮影地点を真上から見た光線図。
///
/// **中心は被写体**（列車・山など）で、カメラはそこから離れた位置に描かれる。
/// カメラを中心に据えると「カメラ・被写体・太陽」の三者関係が潰れて、順光か逆光かが
/// 読めなくなるため、被写体を主役にした配置にしている。
///
/// 「どちらから光が当たるか」は、次の 4 つを重ねて伝える:
/// - 被写体マーカーの明暗の塗り分け（太陽側の半円が明るい）
/// - 太陽の反対側へ伸びる影（長さは仰角、低い太陽ほど長い）
/// - 太陽から被写体へ向かう矢印つき平行光線
/// - 空の色（仰角に連動。夜・薄明・ゴールデンタイム・日中で背景そのものが変わる）
///
/// **雲量はこの 4 つすべてに効く**。太陽位置だけで描くと、雲量 50% の日も 100% の日も
/// まったく同じ絵になり、天気は図の外の数字でしかなくなる。曇天では影が消え、光線の
/// 方向感が失われ、被写体の明暗差が無くなる — その変化を図そのものに出すために
/// `cloudCover` を受け取る。強さの係数は `LightGeometry.directSunFraction` に集約してある。
struct SimulatorCanvas: View {
  enum Style {
    case full
    case compact
  }

  let genre: SpotGenre
  let subjectAzimuth: Double?
  /// カメラ向き。nil（未設定）ではカメラと画角の扇を描かない。仮に真北へ置くと、
  /// 決めてもいない向きから被写体を見ている図になる（`subjectAzimuth` の nil と同じ扱い）
  let cameraAzimuth: Double?
  let sunAzimuth: Double
  let sunElevation: Double
  /// その時刻の雲量。nil は「予報なし」（＝快晴ではない）。デフォルト値を持たせていないのは、
  /// 新しい呼び出し側が渡し忘れたまま快晴の絵を描いてしまうのを防ぐため
  let cloudCover: Int?
  /// 稜線（山・ビルなどの遮蔽物）に隠れて直射光が届かないか。true では雲量に関わらず
  /// 影・光線を描かない（`LightGeometry.isOccludedByRidge` で求める）
  var isOccludedByRidge: Bool = false
  /// カメラの水平画角。既定の 40° はおよそ 50mm 相当で、レンズを選ばない呼び出し側
  /// （一覧行・地図カード）の見え方を変えないための値。焦点距離を持つ画面だけが渡す
  var fovDegrees: Double = 40
  var style: Style = .full
  /// 円盤の背景に敷く地図の中心（＝地点）。渡すと円盤の空の色を半透明にして地図を透かし、
  /// 影を実寸（`mapMetersPerRadius` の縮尺）で描く。現地のどこまで影が掛かるかを、
  /// 別の地図に線を引かずにこの図の中で読めるようにするため
  var mapCenter: CLLocationCoordinate2D? = nil
  /// 予報の提供元が雲量を出しているか（`LightGeometry.description` にそのまま渡す）
  var publishesCloudCover = true

  init(
    genre: SpotGenre, subjectAzimuth: Double?, cameraAzimuth: Double?,
    sunAzimuth: Double, sunElevation: Double, cloudCover: Int?, isOccludedByRidge: Bool = false,
    fovDegrees: Double = 40, style: Style = .full, mapCenter: CLLocationCoordinate2D? = nil,
    publishesCloudCover: Bool = true
  ) {
    self.genre = genre
    self.subjectAzimuth = subjectAzimuth
    self.cameraAzimuth = cameraAzimuth
    self.sunAzimuth = sunAzimuth
    self.sunElevation = sunElevation
    self.cloudCover = cloudCover
    self.isOccludedByRidge = isOccludedByRidge
    self.fovDegrees = fovDegrees
    self.style = style
    self.mapCenter = mapCenter
    self.publishesCloudCover = publishesCloudCover
  }

  /// 地図背景の縮尺（円盤の半径が何メートルか）。影の上限（高さの 6 倍）が円盤に
  /// 収まる大きさにする。高さの代表値が無いジャンル（風景）は影を実寸で描けないので、
  /// 周囲の地形が読める広さを取る
  private var mapMetersPerRadius: Double {
    genre.subjectHeightMeters.map { $0 * 6.6 } ?? 300
  }

  private var isFull: Bool { style == .full }
  private var isSunUp: Bool { sunElevation > 0 }

  /// 直射光がどれだけ残るか（0.08...1）。影・光線・面の明暗はすべてこの割合から導く
  private var directness: Double {
    LightGeometry.directSunFraction(cloudCover: cloudCover, isOccludedByRidge: isOccludedByRidge)
  }

  /// 雲量が分からない時刻（予報の範囲外、または雲量を発表しない気象庁モード）。
  /// 光の質は描かず、太陽の位置だけで決まるもの（向き・影の長さ）だけを描く
  private var isForecastUnknown: Bool { cloudCover == nil }

  /// 影と光線を描くかどうかの判断。キャプションの文言と同じ区分を使うことで、
  /// 「影は出ない」と書いてあるのに影が描かれている、という食い違いを防ぐ。
  /// 雲量が分からないときも影と光線は向きを示すために描く（影は輪郭だけにする）
  private var sharpness: LightGeometry.ShadowSharpness {
    let value = sharpnessForCaption
    return value == .unknown ? .crisp : value
  }

  /// 文字で伝えるときの区分。雲量が分からなければ、そのまま「不明」と言う
  private var sharpnessForCaption: LightGeometry.ShadowSharpness {
    LightGeometry.shadowSharpness(cloudCover: cloudCover, isOccludedByRidge: isOccludedByRidge)
  }

  private var illumination: LightGeometry.Illumination {
    LightGeometry.illumination(
      cameraAzimuth: cameraAzimuth, sunAzimuth: sunAzimuth, sunElevation: sunElevation,
      isOccludedByRidge: isOccludedByRidge)
  }

  /// 描画の詳細度。同じ図を一覧行の 40pt サムネイルから全画面まで使い回すため、
  /// 実際に得られた半径で要素を出し分ける。小さい枠にカメラや光線まで描くと
  /// すべてが重なって、かえって何も読み取れなくなる。
  private enum Detail {
    /// 一覧行のサムネイル。明暗の面と影だけで方向を伝える
    case thumbnail
    /// 3D 画面下部などの中サイズ。カメラと光線まで描く
    case standard
    /// 全画面。方位ラベル・仰角・入射区分の文字も添える
    case full
  }

  private func detail(for radius: CGFloat) -> Detail {
    if isFull { return .full }
    return radius < 26 ? .thumbnail : .standard
  }

  /// 方位ラベル・仰角は円の内側に置くので、外側に確保するのは入射キャプションの分だけ
  private func discGeometry(in size: CGSize) -> (center: CGPoint, radius: CGFloat) {
    let captionSpace: CGFloat = isFull ? 26 : 0
    let center = CGPoint(x: size.width / 2, y: (size.height - captionSpace) / 2)
    return (center, min(size.width, size.height - captionSpace) / 2 - 3)
  }

  var body: some View {
    canvas
      .background {
        if let mapCenter {
          GeometryReader { geo in
            let (center, radius) = discGeometry(in: geo.size)
            let span = mapMetersPerRadius * 2
            // 北を上に固定した静止画として使う（操作できると方位が図とずれる）
            Map(
              initialPosition: .region(
                MKCoordinateRegion(
                  center: mapCenter, latitudinalMeters: span, longitudinalMeters: span)),
              interactionModes: []
            )
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(width: radius * 2, height: radius * 2)
            .clipShape(Circle())
            .position(center)
          }
          .allowsHitTesting(false)
        }
      }
  }

  private var canvas: some View {
    Canvas { ctx, size in
      let (center, radius) = discGeometry(in: size)
      guard radius > 8 else { return }
      let detail = detail(for: radius)

      drawSkyDisc(ctx: ctx, center: center, radius: radius)
      if detail == .full {
        drawCompassRose(ctx: ctx, center: center, radius: radius)
      }
      if isSunUp && !isForecastUnknown {
        drawLightWash(ctx: ctx, center: center, radius: radius)
      }
      if let subjectAzimuth {
        drawSubjectAxisLine(
          ctx: ctx, center: center, radius: radius, azimuth: subjectAzimuth, detail: detail)
      }
      drawShadow(ctx: ctx, center: center, radius: radius)
      if detail != .thumbnail {
        drawCamera(ctx: ctx, center: center, radius: radius)
      }
      drawSubjectMarker(ctx: ctx, center: center, radius: radius)
      if isSunUp && detail != .thumbnail {
        drawSunRays(ctx: ctx, center: center, radius: radius, detail: detail)
      }
      drawSunIcon(ctx: ctx, center: center, radius: radius, detail: detail)
      if detail == .full {
        drawIncidenceCaption(ctx: ctx, size: size, center: center, radius: radius)
      }
    }
  }

  // MARK: - Geometry helpers

  /// 真北0°・時計回りの方位を、Canvas の角度（右方向が0、下方向が正）へ変換する
  private func screenAngle(_ azimuth: Double) -> Double { (azimuth - 90) * .pi / 180 }

  private func point(from center: CGPoint, azimuth: Double, distance: CGFloat) -> CGPoint {
    let a = screenAngle(azimuth)
    return CGPoint(x: center.x + distance * cos(a), y: center.y + distance * sin(a))
  }

  private func subjectRadius(_ radius: CGFloat) -> CGFloat {
    min(24, max(4, radius * 0.17))
  }

  private func cameraRadius(_ radius: CGFloat) -> CGFloat {
    min(13, max(6, radius * 0.09))
  }

  private var cameraDistanceRatio: CGFloat { 0.62 }

  // MARK: - Sky

  private func drawSkyDisc(ctx: GraphicsContext, center: CGPoint, radius: CGFloat) {
    let circle = Path(
      ellipseIn: CGRect(
        x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    let colors = SkyPalette.disc(for: sunElevation, cloudCover: cloudCover)
    // 地図を敷くときは空の色を薄く掛ける（時刻による空の変化は残しつつ、地面を透かす）
    ctx.fill(circle, with: .color(colors.fill.color.opacity(mapCenter == nil ? 1 : 0.45)))
    if isForecastUnknown {
      // 縁を破線にして「光の質は未確定」を示す
      ctx.stroke(
        circle, with: .color(colors.edge.color.opacity(0.8)),
        style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
    } else {
      ctx.stroke(circle, with: .color(colors.edge.color.opacity(0.5)), lineWidth: 1)
    }
  }

  /// 太陽が地平線下のとき、明暗を反転させないための前景色
  private var isDarkSky: Bool { SkyPalette.isDark(sunElevation) }

  private var foregroundInk: Color { isDarkSky ? Color(white: 0.85) : Color(white: 0.28) }

  // MARK: - Compass

  private func drawCompassRose(ctx: GraphicsContext, center: CGPoint, radius: CGFloat) {
    guard isFull else { return }
    let cardinals: [(String, Double)] = [("N", 0), ("E", 90), ("S", 180), ("W", 270)]
    for (label, deg) in cardinals {
      // 夜の図では円の外（明るいシート背景）に白文字を置くと読めなくなるため、
      // ラベルは必ず円の内側に描く
      ctx.draw(
        Text(label).font(.system(size: 11, weight: .semibold))
          .foregroundColor(foregroundInk.opacity(0.85)),
        at: point(from: center, azimuth: deg, distance: radius - 11))
    }
  }

  // MARK: - Light

  /// 太陽の側から差し込む光のグラデーション。円のどちら側が明るいかを面で示す
  private func drawLightWash(ctx: GraphicsContext, center: CGPoint, radius: CGFloat) {
    let sunPt = point(from: center, azimuth: sunAzimuth, distance: radius)
    let farPt = point(
      from: center, azimuth: LightGeometry.shadowAzimuth(sunAzimuth: sunAzimuth),
      distance: radius)
    // 低い太陽ほど光の色を濃い橙に寄せる。ただし曇天では色も方向感も乗らない
    let warmth = max(0, min(1, (25 - sunElevation) / 25)) * directness
    // 雲を通った光は白く拡散する。曇るほど橙成分を抜いて白へ寄せる
    let diffuse = 1 - directness
    let lightColor = Color(
      red: 1.0,
      green: min(1, 0.93 - 0.25 * warmth + 0.07 * diffuse),
      blue: min(1, 0.62 - 0.45 * warmth + 0.38 * diffuse))

    let circle = Path(
      ellipseIn: CGRect(
        x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    ctx.fill(
      circle,
      with: .linearGradient(
        Gradient(colors: [lightColor.opacity(0.75 * directness), lightColor.opacity(0.0)]),
        startPoint: sunPt, endPoint: farPt))
  }

  /// 太陽から被写体へ向かう平行光線。矢印の向きが「光の進む向き」そのものを示す
  private func drawSunRays(
    ctx: GraphicsContext, center: CGPoint, radius: CGFloat, detail: Detail
  ) {
    // 厚い雲の下には向きを持った光線が無い。無理に描くと雲量が変わっても絵が変わらなくなる
    guard sharpness != .absent else { return }
    // 薄雲を通った光は拡散する。本数を減らし破線にすることで「方向は残るが束ではない」を示す
    let isDiffuse = sharpness == .soft

    let a = screenAngle(sunAzimuth)
    // 光の進行方向（太陽 → 被写体）と、それに直交する方向
    let travel = CGVector(dx: -cos(a), dy: -sin(a))
    let perpendicular = CGVector(dx: -sin(a), dy: cos(a))
    let subjectR = subjectRadius(radius)

    let spacing = radius * 0.28
    let offsets: [CGFloat] =
      isDiffuse ? [0] : (detail == .full ? [-1, 0, 1] : [-0.8, 0.8])
    let opacity = (sunElevation < 20 ? 0.95 : 0.75) * (0.35 + 0.65 * directness)
    let rayColor = Color(red: 1.0, green: 0.72, blue: 0.15).opacity(opacity)
    let lineWidth: CGFloat = min(2.5, max(1.6, radius * 0.02))

    for k in offsets {
      let shift = CGVector(dx: perpendicular.dx * spacing * k, dy: perpendicular.dy * spacing * k)
      // 円周付近から被写体の手前までを結ぶ
      let startDistance = radius * 0.82
      let start = CGPoint(
        x: center.x - travel.dx * startDistance + shift.dx,
        y: center.y - travel.dy * startDistance + shift.dy)
      let endDistance = subjectR + max(6, radius * 0.09)
      let end = CGPoint(
        x: center.x - travel.dx * endDistance + shift.dx,
        y: center.y - travel.dy * endDistance + shift.dy)

      var path = Path()
      path.move(to: start)
      path.addLine(to: end)
      ctx.stroke(
        path, with: .color(rayColor),
        style: StrokeStyle(
          lineWidth: lineWidth, lineCap: .round,
          dash: isDiffuse ? [lineWidth * 1.6, lineWidth * 2.2] : []))

      let arrowAngle = atan2(travel.dy, travel.dx)
      drawArrowhead(
        ctx: ctx, at: end, angle: arrowAngle, size: min(9, max(5, radius * 0.07)), color: rayColor,
        lineWidth: lineWidth)
    }
  }

  /// 被写体が落とす影。太陽の反対側へ、仰角が低いほど長く伸びる。
  /// 濃さは雲量が決める（曇天では影そのものが出ない）。長さは仰角だけで決まる幾何なので
  /// 雲量では変えない — 変えると「影の長さ ＝ 太陽の高さ」という読み方が壊れる
  private func drawShadow(ctx: GraphicsContext, center: CGPoint, radius: CGFloat) {
    guard let ratio = LightGeometry.shadowLengthRatio(sunElevation: sunElevation) else { return }
    // 直射がここまで落ちると地面に影は出ない
    guard sharpness != .absent else { return }
    let subjectR = subjectRadius(radius)
    let length: CGFloat
    if mapCenter != nil,
      let shadow = LightGeometry.shadowLength(
        sunElevation: sunElevation, subjectHeightMeters: genre.subjectHeightMeters)
    {
      // 地図の上では実寸で描く
      length = radius * CGFloat(shadow.meters / mapMetersPerRadius)
    } else {
      length = min(radius * 0.92, subjectR * CGFloat(ratio) * 1.4)
      guard length > subjectR * 0.4 else { return }
    }

    let shadowAzimuth = LightGeometry.shadowAzimuth(sunAzimuth: sunAzimuth)
    let a = screenAngle(shadowAzimuth)
    let dir = CGVector(dx: cos(a), dy: sin(a))
    let perpendicular = CGVector(dx: -sin(a), dy: cos(a))
    let halfWidth = subjectR * 0.62

    // 根元は被写体幅、先端はすぼまる台形で影を表す
    let tip = CGPoint(x: center.x + dir.dx * length, y: center.y + dir.dy * length)
    var path = Path()
    path.move(
      to: CGPoint(
        x: center.x + perpendicular.dx * halfWidth, y: center.y + perpendicular.dy * halfWidth))
    path.addLine(
      to: CGPoint(
        x: tip.x + perpendicular.dx * halfWidth * 0.45,
        y: tip.y + perpendicular.dy * halfWidth * 0.45))
    path.addLine(
      to: CGPoint(
        x: tip.x - perpendicular.dx * halfWidth * 0.45,
        y: tip.y - perpendicular.dy * halfWidth * 0.45))
    path.addLine(
      to: CGPoint(
        x: center.x - perpendicular.dx * halfWidth, y: center.y - perpendicular.dy * halfWidth))
    path.closeSubpath()

    if isForecastUnknown {
      // 影が出るかどうかは雲量しだいなので塗らない。向きと長さは太陽の位置だけで決まるので輪郭で示す
      ctx.stroke(
        path, with: .color(Color(white: 0.35)),
        style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
      return
    }

    ctx.fill(
      path,
      with: .linearGradient(
        Gradient(colors: [
          Color.black.opacity(0.42 * directness), Color.black.opacity(0.06 * directness),
        ]),
        startPoint: center, endPoint: tip))
  }

  // MARK: - Subject

  /// 被写体マーカー。太陽側の半分を明るく、反対側を暗く塗り分けることで、
  /// 光がどちらの面に当たっているかをマーカー単体で読み取れるようにする。
  ///
  /// 雲量が上がるほど明部と暗部は中間色へ収束する。曇天で面の明暗が残っていると
  /// 「光の向きが読める」という誤った印象を与えるため、差が消えること自体が情報になる。
  /// 一覧行のサムネイルでは影とこの塗り分けだけが手がかりなので、ここが効くかどうかは大きい
  private func drawSubjectMarker(ctx: GraphicsContext, center: CGPoint, radius: CGFloat) {
    let r = subjectRadius(radius)
    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)

    if isSunUp {
      // 雲量が分からないときは夕日の橙に寄せない（夕焼けになるかは雲しだい）
      let warmth =
        isForecastUnknown ? 0 : max(0, min(1, (25 - sunElevation) / 25)) * directness
      let shade: RGB = (0.30, 0.32, 0.38)
      let litUnderClearSky: RGB = (1.0, 0.90 - 0.15 * warmth, 0.55 - 0.30 * warmth)
      // 曇天での収束先。明暗の中間（＝どちらの面も同じ明るさ）
      let flat = mix(shade, litUnderClearSky, 0.5)
      let darkColor = mix(flat, shade, directness)
      let litColor = mix(flat, litUnderClearSky, directness)

      // 暗部（全体）→ 明部（太陽側の半円）の順に重ねる
      ctx.fill(Path(ellipseIn: rect), with: .color(color(darkColor)))

      let a = Angle(radians: screenAngle(sunAzimuth))
      var lit = Path()
      lit.move(to: center)
      lit.addArc(
        center: center, radius: r,
        startAngle: a - .degrees(90), endAngle: a + .degrees(90), clockwise: false)
      lit.closeSubpath()
      ctx.fill(lit, with: .color(color(litColor)))
    } else {
      ctx.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.26, green: 0.28, blue: 0.36)))
    }

    ctx.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.85)), lineWidth: 1.5)
    ctx.draw(
      Text(Image(systemName: genre.icon))
        .font(.system(size: r * 0.9, weight: .semibold))
        .foregroundColor(.white),
      at: center)
  }

  /// 被写体の軸線（線路 / 滑走路）。被写体マーカーを貫く形で両側に伸ばす
  private func drawSubjectAxisLine(
    ctx: GraphicsContext, center: CGPoint, radius: CGFloat, azimuth: Double, detail: Detail
  ) {
    let color = genre.axisColor
    let p1 = point(from: center, azimuth: azimuth, distance: radius)
    let p2 = point(from: center, azimuth: azimuth + 180, distance: radius)
    let lineWidth = min(4, max(2, radius * 0.03))

    var path = Path()
    path.move(to: p1)
    path.addLine(to: p2)
    ctx.stroke(
      path, with: .color(color.opacity(0.9)),
      style: StrokeStyle(
        lineWidth: lineWidth, lineCap: .round,
        dash: detail == .thumbnail ? [4, 2] : [8, 4]))

    guard genre.showsDirectionArrow else { return }
    let arrowSize = min(10, max(4, radius * 0.08))
    let arrowTip = point(from: center, azimuth: azimuth, distance: radius - arrowSize * 0.5)
    drawArrowhead(
      ctx: ctx, at: arrowTip, angle: screenAngle(azimuth), size: arrowSize, color: color,
      lineWidth: lineWidth * 0.7)
  }

  // MARK: - Camera

  /// カメラは被写体から「カメラ方位の逆方向」に置く（カメラは被写体を向いているため）。
  /// 画角を薄い扇で描くことで、被写体のどの面をカメラが見ているかを示す
  private func drawCamera(ctx: GraphicsContext, center: CGPoint, radius: CGFloat) {
    guard let cameraAzimuth else { return }
    let camAzimuth = (cameraAzimuth + 180).truncatingRemainder(dividingBy: 360)
    let distance = radius * cameraDistanceRatio
    let camPt = point(from: center, azimuth: camAzimuth, distance: distance)

    // 画角はレンズの焦点距離から決まる（望遠ほど細い扇）。被写体を覆い隠して
    // 明暗の塗り分けを濁さないよう、扇は被写体をわずかに包む長さで止める
    let halfAngle = fovDegrees / 2
    let reach = distance + subjectRadius(radius) * 0.9
    let left = point(from: camPt, azimuth: cameraAzimuth - halfAngle, distance: reach)
    let right = point(from: camPt, azimuth: cameraAzimuth + halfAngle, distance: reach)
    var fov = Path()
    fov.move(to: camPt)
    fov.addLine(to: left)
    fov.addLine(to: right)
    fov.closeSubpath()
    ctx.fill(fov, with: .color(.teal.opacity(isDarkSky ? 0.30 : 0.18)))

    let r = cameraRadius(radius)
    let circle = Path(
      ellipseIn: CGRect(x: camPt.x - r, y: camPt.y - r, width: r * 2, height: r * 2))
    ctx.fill(circle, with: .color(.teal))
    ctx.stroke(circle, with: .color(.white.opacity(0.9)), lineWidth: 1.5)
    ctx.draw(
      Text(Image(systemName: "camera.fill")).font(.system(size: r * 0.9))
        .foregroundColor(.white),
      at: camPt)
  }

  // MARK: - Sun

  private func drawSunIcon(
    ctx: GraphicsContext, center: CGPoint, radius: CGFloat, detail: Detail
  ) {
    // 地平線下でも示しているのは太陽の方位。月は計算していないため月アイコンは使わない
    // 曇天で燦々と輝く太陽を描くと、雲量を動かしても変わらない部分がここに残ってしまう。
    // 空にどう見えているか（雲に隠れているか）をアイコン自体でも示す
    let iconName: String
    let iconColor: Color
    if !isSunUp {
      iconName = "sun.horizon.fill"
      iconColor = .init(white: 0.75)
    } else {
      switch sharpness {
      case .soft:
        iconName = "cloud.sun.fill"
        iconColor = .init(red: 0.80, green: 0.74, blue: 0.62)
      case .absent:
        iconName = "cloud.fill"
        iconColor = .init(white: 0.58)
      case .crisp, .unknown:
        // 雲量が分からないときは塗りつぶさない（晴れて見えている太陽ではなく、方位の印）
        iconName = isForecastUnknown ? "sun.max" : "sun.max.fill"
        iconColor = isForecastUnknown || sunElevation < 20 ? .orange : .yellow
      }
    }
    let size = min(22, max(11, radius * 0.17))
    // 円からはみ出して切れないよう、アイコンの半径分だけ内側に寄せる
    let sunPt = point(from: center, azimuth: sunAzimuth, distance: radius - size * 0.62)

    // 背景の空色と競合しないよう、太陽の下に縁取りの円を敷く
    let halo = size * 0.58
    ctx.fill(
      Path(
        ellipseIn: CGRect(
          x: sunPt.x - halo, y: sunPt.y - halo, width: halo * 2, height: halo * 2)),
      with: .color(isDarkSky ? .black.opacity(0.5) : .white.opacity(0.75)))
    ctx.draw(
      Text(Image(systemName: iconName)).font(.system(size: size)).foregroundColor(iconColor),
      at: sunPt)

    guard detail == .full else { return }
    // 仰角の数値は太陽アイコンの内側に添える（円の外に出すと暗い空の配色で読めなくなる）
    let labelPt = point(from: center, azimuth: sunAzimuth, distance: radius - size * 0.62 - 20)
    ctx.draw(
      Text(String(format: "%.0f°", sunElevation))
        .font(.system(size: 10, weight: .semibold, design: .monospaced))
        .foregroundColor(foregroundInk.opacity(0.9)),
      at: labelPt)
  }

  // MARK: - Caption

  /// 光の向きと質のラベル。良し悪しは述べず、光がどこから来て、どんな影が出るかだけを
  /// 言葉でも補う。文言は `LightGeometry.description` に集約してあり、3D 画面と共通
  private func drawIncidenceCaption(
    ctx: GraphicsContext, size: CGSize, center: CGPoint, radius: CGFloat
  ) {
    let text = LightGeometry.description(
      illumination: illumination, cloudCover: cloudCover, publishesCloudCover: publishesCloudCover)
    let color: Color
    switch illumination {
    case .sunlit:
      // 影が出ない・出方が不明な状態まで橙で書くと、直射があるように読めてしまう
      color = sharpnessForCaption == .crisp || sharpnessForCaption == .soft ? .orange : .secondary
    case .belowHorizon:
      color = .indigo
    case .occludedByRidge, .cameraUnset:
      color = .secondary
    }
    ctx.draw(
      Text(text).font(.system(size: 11, weight: .semibold)).foregroundColor(color),
      at: CGPoint(x: size.width / 2, y: min(size.height - 8, center.y + radius + 16)))
  }

  // MARK: - Primitives

  /// 明暗を雲量で補間するため、成分を保ったまま混ぜられる中間表現。
  /// SwiftUI の Color は成分を取り出して混ぜられないので、混色は生の値で行う
  private typealias RGB = (r: Double, g: Double, b: Double)

  private func mix(_ from: RGB, _ to: RGB, _ t: Double) -> RGB {
    (
      from.r + (to.r - from.r) * t,
      from.g + (to.g - from.g) * t,
      from.b + (to.b - from.b) * t
    )
  }

  private func color(_ rgb: RGB) -> Color {
    Color(red: rgb.r, green: rgb.g, blue: rgb.b)
  }

  private func drawArrowhead(
    ctx: GraphicsContext, at point: CGPoint, angle: Double, size: CGFloat, color: Color,
    lineWidth: CGFloat
  ) {
    let left = CGPoint(
      x: point.x + size * cos(angle + .pi * 0.8),
      y: point.y + size * sin(angle + .pi * 0.8))
    let right = CGPoint(
      x: point.x + size * cos(angle - .pi * 0.8),
      y: point.y + size * sin(angle - .pi * 0.8))
    var path = Path()
    path.move(to: left)
    path.addLine(to: point)
    path.addLine(to: right)
    ctx.stroke(
      path, with: .color(color),
      style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
  }
}

// MARK: - Preview

/// 太陽条件を固定し、雲量だけを変えた比較。
///
/// 実機で見ても、その日の予報に曇天の時刻が無ければ晴れの絵しか出ず、雲量による違いを
/// 見比べられない。描画を変えたときはここで確認する。右端の小さい図は一覧行での見え方
#Preview("雲量による見え方の違い") {
  let samples: [(label: String, cloudCover: Int?)] = [
    ("快晴 0%", 0),
    ("晴れ 40%", 40),
    ("曇りがち 70%", 70),
    ("曇り 100%", 100),
    ("予報なし", nil),
  ]

  return ScrollView {
    VStack(spacing: 18) {
      ForEach(samples, id: \.label) { sample in
        VStack(spacing: 4) {
          Text(sample.label)
            .font(.caption.bold())
            .frame(maxWidth: .infinity, alignment: .leading)
          HStack(spacing: 16) {
            SimulatorCanvas(
              genre: .railway, subjectAzimuth: 30, cameraAzimuth: 300,
              sunAzimuth: 120, sunElevation: 25, cloudCover: sample.cloudCover
            )
            .frame(width: 210, height: 236)

            SimulatorCanvas(
              genre: .railway, subjectAzimuth: 30, cameraAzimuth: 300,
              sunAzimuth: 120, sunElevation: 25, cloudCover: sample.cloudCover,
              style: .compact
            )
            .frame(width: 40, height: 40)

            Spacer()
          }
        }
      }
    }
    .padding()
  }
}
