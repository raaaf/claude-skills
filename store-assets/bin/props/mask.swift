import Vision
import CoreImage
let a = CommandLine.arguments
let ci = CIImage(contentsOf: URL(fileURLWithPath: a[1]))!
let h = VNImageRequestHandler(ciImage: ci)
let r = VNGenerateForegroundInstanceMaskRequest()
try h.perform([r])
guard let o = r.results?.first else { print("none"); exit(1) }
let m = try o.generateScaledMaskForImage(forInstances: o.allInstances, from: h)
let out = CIImage(cvPixelBuffer: m)
try CIContext().writePNGRepresentation(of: out, to: URL(fileURLWithPath: a[2]), format: .L8, colorSpace: CGColorSpace(name: CGColorSpace.linearGray)!)
print("ok", out.extent.size)
