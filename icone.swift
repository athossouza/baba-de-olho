// Monitor com uma lua dormindo. Uso: swift icone.swift <pasta de saída>
import AppKit
import SwiftUI

struct Estrela: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4
            let raio: CGFloat = i.isMultiple(of: 2) ? 0.5 : 0.18
            let ponto = CGPoint(x: r.midX + cos(a) * raio * r.width, y: r.midY + sin(a) * raio * r.height)
            if i == 0 { p.move(to: ponto) } else { p.addLine(to: ponto) }
        }
        p.closeSubpath()
        return p
    }
}

func cor(_ h: UInt32) -> Color {
    Color(.sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255)
}

/// Desenho em 824 pt, a área útil da grade de ícones do macOS (1024 com margem de 100).
struct Desenho: View {
    var body: some View {
        let verde = cor(0x68E4DA)
        ZStack {
            LinearGradient(colors: [cor(0x243B75), cor(0x0B102B)], startPoint: .top, endPoint: .bottom)
            RoundedRectangle(cornerRadius: 112).stroke(verde, lineWidth: 44)
                .frame(width: 603, height: 478).offset(y: -18)
            Capsule().fill(verde).frame(width: 239, height: 40).offset(y: 299)
            Path { p in
                p.move(to: CGPoint(x: 402, y: 244))
                p.addCurve(to: CGPoint(x: 551, y: 455), control1: CGPoint(x: 184, y: 272), control2: CGPoint(x: 248, y: 627))
                p.addCurve(to: CGPoint(x: 402, y: 244), control1: CGPoint(x: 429, y: 484), control2: CGPoint(x: 337, y: 345))
            }.fill(cor(0xFFDA89))
            Path { p in
                p.move(to: CGPoint(x: 325, y: 418))
                p.addCurve(to: CGPoint(x: 384, y: 430), control1: CGPoint(x: 336, y: 445), control2: CGPoint(x: 363, y: 449))
            }.stroke(cor(0x472D47), style: StrokeStyle(lineWidth: 14, lineCap: .round))
            Estrela().fill(cor(0xE4FFFF)).frame(width: 116, height: 135).offset(x: 85, y: -94)
            Estrela().fill(cor(0xE4FFFF)).frame(width: 41, height: 48).offset(x: 180, y: -162)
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
    let forma = RoundedRectangle(cornerRadius: 185, style: .continuous)
    let mac = Desenho().clipShape(forma)
        .overlay(forma.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.04)],
                                                   startPoint: .top, endPoint: .bottom), lineWidth: 5))
        .shadow(color: .black.opacity(0.3), radius: 12, y: 10).frame(width: 1024, height: 1024)
    for s in [16, 32, 128, 256, 512] {
        try png(mac, s, 1024, set.appendingPathComponent("icon_\(s)x\(s).png"))
        try png(mac, s * 2, 1024, set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
    }
    try png(mac, 256, 1024, dir.appendingPathComponent("icone.png"))
    try png(Desenho(), 180, 824, dir.appendingPathComponent("iphone.png")) // o iOS arredonda os cantos
}
