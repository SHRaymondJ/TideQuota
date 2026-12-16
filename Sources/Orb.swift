import SwiftUI
import CoreGraphics

// Render glass independently of the text, at display scale. The waterline tracks
// the remaining percentage; the color behind the numerals stays relatively dark.
enum Lens {
    private typealias RGB = SIMD3<Double>
    private static let water = [RGB(0.04,0.94,0.94), RGB(1,0.51,0.28), RGB(0.44,0.55,1.0)]
    private static let pearl = [RGB(0.43,1,0.94), RGB(1,0.73,0.48), RGB(0.76,0.64,1)]
    private static let cache = NSCache<NSString,CGImage>()
    private static func sq(_ x: Double) -> Double { x*x }
    private static func glow(_ x: Double) -> Double {
        let s = 1 + x*x*0.27
        return 1/(s*s*s*s)
    }

    static func image(_ index: Int, percent: Int?) -> CGImage {
        let key = "\(index)/\(percent ?? -1)" as NSString
        if let result = cache.object(forKey: key) { return result }
        let n = 288
        var rgba = [UInt8](repeating: 0, count: n*n*4)
        let base = water[index], highlight = pearl[index]
        let fill = Double(percent ?? 0)/100
        let phase = [0.04, 0.42, 0.75][index]
        let white = RGB(repeating: 1.0)
        let sky = RGB(0.69,0.85,1)
        let angle = Double(index) * 0.42
        let idle = percent == nil
        for i in 0..<n {
            let x = (Double(i)+0.5)*2/Double(n)-1
            let amount = min(1, min(fill, 1-fill)*14)
            let crest = 1 - 2*fill + amount*(0.043*cos(6.2*x + phase) - x*0.023)
            let back = crest + amount*(0.022*sin(5*x + angle))
            let f1 = 0.77 - sq(x + 0.10 - angle*0.15)*0.63
            let f2 = 0.53 + sin(3.6*x + 0.5 + angle)*0.18
            let f3 = 0.87 - sq(x - 0.3)*0.42
            let f4 = 0.57 - sin(3.7*x + angle)*0.21
            for j in 0..<n {
                let y = (Double(j)+0.5)*2/Double(n)-1
                let r = sqrt(x*x+y*y)
                if r >= 1 { continue }
                let edge = 1-r
                let fresnel = glow(edge/0.18)
                var light = RGB(0.026,0.075,0.115) + base*(idle ? 0.018:0.035)
                light += sky*(0.13*fresnel + 0.2*glow(edge/0.042))
                light += base*((idle ? 0.055:0.12)*glow(edge/0.12))
                let d = y-crest
                if fill > 0 {
                    let depth = min(1.0,max(0.0, (y-crest)/max(0.01,1-crest)))
                    let surface = min(1.0,max(0.0,d/0.03+0.5))
                    let caustic = 0.15*glow((y-f1)/0.067) + 0.13*glow((y-f2)/0.07) + 0.10*glow((y-f3)/0.10) + 0.09*glow((y-f4)/0.058)
                    let thread = glow((y-f1)/0.016) + glow((y-f2)/0.018) + glow((y-f4)/0.020)
                    let beam = 0.18*glow((x+0.11)/0.32)*glow((y-f1)/0.042) + 0.14*glow((x-0.56)/0.16)*glow((y-f2)/0.045)
                    let lens = 0.15 + 0.14*sq(depth) + 0.12*fresnel + 0.115*glow((y-0.78)/0.35)
                    light += base*((lens+caustic)*surface)
                    light += highlight*((caustic*0.48+thread*0.072+beam)*surface)
                    light += white*(surface*(beam+thread*0.018))
                    if fill < 1 {
                        let attenuation = 1-0.63*glow(x/0.62)*glow(y/0.24)
                        light += base*(0.33*glow(d/0.16)*attenuation)
                        light += highlight*((0.45*glow(d/0.036)+0.31*glow((y-back)/0.014))*attenuation)
                        light += white*((0.83*glow(d/0.009)+0.25*glow((y-back)/0.007))*attenuation)
                    }
                }
                let shine = glow((x+0.56)/0.19) * glow((edge-0.093)/0.055) * max(0,-y)
                let halo = glow((x+0.56)/0.33) * glow((edge-0.11)/0.13) * max(0,-y)
                light += sky*(shine*0.85 + halo*0.27)
                light += sky*(glow((edge-0.073)/0.015)*0.055)
                light += (sky+base*0.28)*(glow(edge/0.011)*(0.34+0.19*abs(y)))
                if idle { light = light*0.8 + base*(0.09*glow((y-0.77)/0.25)) }
                if percent != nil && percent! <= 7 {
                    light += base*(0.37*glow((y-0.80)/0.23)+0.11*fresnel)
                }
                let k = (j*n+i)*4
                let a = min(1,edge*Double(n)*0.5)*255
                rgba[k] = UInt8(min(1,light.x)*a)
                rgba[k+1] = UInt8(min(1,light.y)*a)
                rgba[k+2] = UInt8(min(1,light.z)*a)
                rgba[k+3] = UInt8(a)
            }
        }
        let data = CGDataProvider(data: Data(rgba) as CFData)!
        let image = CGImage(width: n,height: n,bitsPerComponent: 8,bitsPerPixel: 32,bytesPerRow: 4*n,space: CGColorSpace(name: CGColorSpace.sRGB)!,bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),provider: data,decode: nil,shouldInterpolate: true,intent: .defaultIntent)!
        cache.countLimit = 12
        cache.setObject(image, forKey: key)
        return image
    }
}
