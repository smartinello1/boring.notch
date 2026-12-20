//
//  SettingsTextField.swift
//  boringNotch
//

import SwiftUI

/// A settings row with its label on the left and a clearly visible, bordered
/// field with a grey example on the right.
struct SettingsTextField<Trailing: View>: View {
    let label: String
    let example: String
    @Binding var text: String
    var width: CGFloat? = nil
    var secure = false
    var onSubmit: () -> Void = {}
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        LabeledContent(label) {
            HStack {
                Group {
                    if secure {
                        SecureField(label, text: $text, prompt: Text(example))
                    } else {
                        TextField(label, text: $text, prompt: Text(example))
                    }
                }
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .frame(width: width)
                .frame(maxWidth: width == nil ? .infinity : nil)
                .onSubmit(onSubmit)
                trailing()
            }
        }
    }
}

extension SettingsTextField where Trailing == EmptyView {
    init(label: String, example: String, text: Binding<String>, width: CGFloat? = nil,
         secure: Bool = false, onSubmit: @escaping () -> Void = {}) {
        self.init(label: label, example: example, text: text, width: width, secure: secure,
                  onSubmit: onSubmit, trailing: { EmptyView() })
    }
}
