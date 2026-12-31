import SwiftUI

struct MonthlyMessageBody: View {
    let message: MonthlyMessage

    var body: some View {
        Group {
            if message.messageFormat == "markdown" {
                let blocks = MonthlyMessageText.markdownBlocks(message.message)
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        blockView(block)
                    }
                }
            } else {
                Text(MonthlyMessageText.withLinks(message.message))
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MonthlyMessageText.Block) -> some View {
        switch block.kind {
        case .body:
            Text(block.text)
        case let .heading(level):
            Text(block.text).font(level <= 2 ? .title3.bold() : .headline)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
        case .quote:
            HStack(alignment: .top, spacing: 10) {
                Rectangle().fill(.secondary.opacity(0.4)).frame(width: 3)
                Text(block.text).foregroundStyle(.secondary)
            }.fixedSize(horizontal: false, vertical: true)
        case let .list(marker):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: marker)
                Text(block.text)
            }
        case .code:
            Text(block.text).font(.system(.body, design: .monospaced))
                .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        case .space:
            Color.clear.frame(height: 9).accessibilityHidden(true)
        }
    }
}
