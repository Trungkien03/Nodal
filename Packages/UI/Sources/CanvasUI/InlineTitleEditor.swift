import NodalCore
import SwiftUI

/// Ô sửa tiêu đề đặt đúng lên nút (nhấp đúp hoặc Enter), đi theo camera.
struct InlineTitleEditor: View {
    let editor: CanvasEditor
    let id: ObjectID
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let _ = editor.cameraTick
        if let r = editor.viewFrame(of: id) {
            let style = editor.textStyle(of: id)
            TextField("", text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.center)
                .font(.system(size: max(style.size, 9)))
                .foregroundStyle(Color(hex: style.color))
                .tint(Color(hex: Palette.coral))
                .frame(width: max(r.width - 16, 40))
                .position(x: r.midX, y: r.midY)
                .focused($focused)
                .onSubmit { editor.endEditing(text) }
                #if os(macOS)
                .onExitCommand { editor.endEditing(nil) }
                #endif
                .onChange(of: text) { _, new in editor.editingDraft = new }
                .onChange(of: focused) { _, now in if !now, editor.editing == id { editor.endEditing(text) } }
                .onAppear {
                    text = editor.state.title(of: id) ?? ""
                    editor.editingDraft = text
                    focused = true
                }
                .transition(.opacity)
        }
    }
}
