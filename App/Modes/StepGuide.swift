import SwiftUI

struct StepGuide: View {
    @ObservedObject var camera: Camera
    private var next: String {
        let i = camera.stepIndex+1
        guard camera.steps.indices.contains(i) else { return "Завершить" }
        let step = camera.steps[i]
        return step.part.title + " · " + step.instruction
    }
    var body: some View {
        if camera.currentStep != nil {
            VStack(spacing:4) {
                Text("\(camera.stepIndex+1) из \(camera.steps.count)  ·  Далее — \(next)")
                    .monospacedDigit()
                if !camera.guide.isEmpty && camera.status.isEmpty {
                    Text(camera.guide).foregroundStyle(.yellow)
                }
                Text("Кромка не определена · предупреждения выкл.")
                    .font(.caption2)
            }
            .font(.caption.weight(.medium)).multilineTextAlignment(.center)
            .foregroundStyle(.white).padding(.horizontal,12).padding(.vertical,6)
            .background(.black.opacity(0.76),in:RoundedRectangle(cornerRadius:16))
        } else {
            Button("К разметке") { camera.mode = .shave }.buttonStyle(.glass)
        }
    }
}
