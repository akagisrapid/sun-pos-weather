import SwiftUI

/// 3D シーンの上に重ねる「いまどの向きから見ているか」の表示。
///
/// 3D は自由に回せるぶん方角を見失いやすい。地面の N/E/S/W マーカーだけでは、
/// カメラがどちらを向いているかを数字で確かめられないため、方位を明示する。
/// ここに出す値がそのまま地点の `cameraAzimuth`（＝順光・逆光の判定基準）になる
struct CameraHeadingBadge: View {
  let azimuth: Double

  var body: some View {
    Label(
      String(format: "カメラ %.0f° %@", normalized, compassLabel),
      systemImage: "camera.fill"
    )
    .font(.caption2.bold())
    .padding(.horizontal, 8)
    .padding(.vertical, 5)
    .background(.ultraThinMaterial, in: Capsule())
  }

  private var normalized: Double { LightGeometry.normalizedAzimuth(azimuth) }

  private var compassLabel: String {
    let directions = [
      "北", "北北東", "北東", "東北東", "東", "東南東", "南東", "南南東",
      "南", "南南西", "南西", "西南西", "西", "西北西", "北西", "北北西",
    ]
    return directions[Int((normalized + 11.25) / 22.5) % 16]
  }
}
