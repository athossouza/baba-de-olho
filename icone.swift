// Desenha o ícone: um olho atento cuja íris guarda a lua. Uso: swift icone.swift <pasta de saída>
import AppKit
import SwiftUI

struct Amendoa: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addCurve(to: CGPoint(x: r.maxX, y: r.midY), control1: CGPoint(x: r.minX + r.width * 0.24, y: r.minY - r.height * 0.17),
                   control2: CGPoint(x: r.maxX - r.width * 0.24, y: r.minY - r.height * 0.17))
        p.addCurve(to: CGPoint(x: r.minX, y: r.midY), control1: CGPoint(x: r.maxX - r.width * 0.24, y: r.maxY + r.height * 0.17),
                   control2: CGPoint(x: r.minX + r.width * 0.24, y: r.maxY + r.height * 0.17))
        return p
    }
}

func cor(_ h: UInt32) -> Color {
    Color(.sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255)
}

/// Desenho em 824 pt, a área útil da grade de ícones do macOS (1024 com margem de 100).
struct Desenho: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [cor(0x3E5BA9), cor(0x1B2559)], startPoint: .top, endPoint: .bottom)
            ZStack {
                Amendoa().fill(cor(0xFFF4DC))
                Circle().fill(LinearGradient(colors: [cor(0x22306E), cor(0x121A42)], startPoint: .top, endPoint: .bottom))
                    .frame(width: 318, height: 318)
                Circle().fill(cor(0xFFD166)).frame(width: 206, height: 206)
                    .mask(ZStack {
                        Rectangle()
                        Circle().frame(width: 180, height: 180).offset(x: 52, y: -30).blendMode(.destinationOut)
                    }.compositingGroup())
                    .offset(x: -6, y: 4)
                Circle().fill(.white).frame(width: 34, height: 34).offset(x: 58, y: -52)
            }
            .frame(width: 640, height: 392)
        }
        .frame(width: 824, height: 824)
    }
}

@MainActor func png(_ v: some View, _ px: Int, _ base: CGFloat, _ url: URL) throws {
    let r = ImageRenderer(content: v)
    r.scale = CGFloat(px) / base
    try NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!.write(to: url)
}

try MainActor.assumeIsolated {
    let dir = URL(fileURLWithPath: CommandLine.arguments[1])
    let set = dir.appendingPathComponent("Icone.iconset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    let mac = Desenho().clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 12, y: 10).frame(width: 1024, height: 1024)
    for s in [16, 32, 128, 256, 512] {
        try png(mac, s, 1024, set.appendingPathComponent("icon_\(s)x\(s).png"))
        try png(mac, s * 2, 1024, set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
    }
    try png(mac, 256, 1024, dir.appendingPathComponent("icone.png"))
    try png(Desenho(), 180, 824, dir.appendingPathComponent("iphone.png")) // o iOS arredonda os cantos
}
