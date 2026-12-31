// Desenha o ícone: um olho em traço único com a lua no lugar da íris. Uso: swift icone.swift <pasta de saída>
import AppKit
import SwiftUI

struct Palpebras: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.midY), control: CGPoint(x: r.midX, y: r.minY - r.height / 2))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.midY), control: CGPoint(x: r.midX, y: r.maxY + r.height / 2))
        p.closeSubpath()
        return p
    }
}

func cor(_ h: UInt32) -> Color {
    Color(.sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255)
}

func degrade(_ topo: UInt32, _ base: UInt32) -> LinearGradient {
    LinearGradient(colors: [cor(topo), cor(base)], startPoint: .top, endPoint: .bottom)
}

/// Desenho em 824 pt, a área útil da grade de ícones do macOS (1024 com margem de 100).
struct Desenho: View {
    var body: some View {
        ZStack {
            degrade(0x6C7BF2, 0x2B2F8F)
            Palpebras().stroke(degrade(0xFFFFFF, 0xDDE4FF), style: StrokeStyle(lineWidth: 48, lineCap: .round, lineJoin: .round))
                .frame(width: 570, height: 344)
            Circle().fill(degrade(0xFFFFFF, 0xDDE4FF)).frame(width: 232, height: 232)
                .mask(ZStack {
                    Rectangle()
                    Circle().frame(width: 182, height: 182).offset(x: 50, y: -38).blendMode(.destinationOut)
                }.compositingGroup())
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
