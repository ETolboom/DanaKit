#if DEBUG
import SwiftUI

/// Shows the records from `debugReadTempBasalHistory`. Not translated, since it is only in debug builds
struct DanaKitDebugHistoryView: View {
    @Environment(\.dismiss) private var dismiss

    let text: String

    var body: some View {
        NavigationView {
            ScrollView {
                Text(verbatim: text)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(Text(verbatim: "Temp basal history"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: { dismiss() }) {
                        Text(verbatim: "Done")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
#endif
