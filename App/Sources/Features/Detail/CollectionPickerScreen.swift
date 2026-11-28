import AniLibertyKit
import SwiftUI

/// Compact collection chooser behind «В коллекцию»: five statuses and «Убрать из коллекций», with the
/// release's current status marked.
///
/// The picker is deliberately as small as ``EpisodePickerScreen``: one column of glass rows, its own
/// focus engine and a single job. Choosing a row applies the change immediately; a failure keeps the
/// screen open, restores the previous status and shows the reason.
struct CollectionPickerScreen: View {
    let account: ReleaseAccountModel

    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedRow: String?
    @State private var localMessage: DetailAccountMessage?
    @State private var isSubmitting = false

    /// Focus value of the remove row, which is not a `CollectionType`.
    private static let removeRowKey = "REMOVE"

    var body: some View {
        ZStack {
            AniTVBackground()
            VStack(alignment: .leading, spacing: 24) {
                Text("detail.collection.title")
                    .font(DesignTokens.Typography.screenTitle)
                    .foregroundStyle(.white)
                VStack(spacing: 12) {
                    ForEach(CollectionType.allCases, id: \.rawValue) { type in
                        row(for: type)
                    }
                    if account.collection != nil {
                        removeRow
                    }
                }
                .frame(maxWidth: 640, alignment: .leading)
                if let message = localMessage ?? account.collectionMessage {
                    DetailAccountMessageView(message: message, identifier: "collectionPicker.message")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, DesignTokens.screenInset)
            .padding(.vertical, 48)
        }
        .onAppear(perform: takeDefaultFocus)
        .onExitCommand { dismiss() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collectionPicker.screen")
    }

    private func row(for type: CollectionType) -> some View {
        let isCurrent = account.collection == type
        return Button {
            apply(type)
        } label: {
            HStack(spacing: 12) {
                Text(type.titleKey)
                    .font(.system(size: 22, weight: .medium))
                Spacer(minLength: 0)
                if isCurrent {
                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Palette.accent)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .disabled(isSubmitting || account.isCollectionBusy)
        .overlay {
            if isCurrent {
                Capsule().strokeBorder(Palette.accent, lineWidth: 2)
            }
        }
        .focused($focusedRow, equals: type.rawValue)
        .accessibilityIdentifier("collectionPicker.option.\(type.rawValue)")
        .accessibilityValue(isCurrent ? Text("detail.collection.selected") : Text(verbatim: ""))
    }

    private var removeRow: some View {
        Button {
            apply(nil)
        } label: {
            Label("detail.collection.remove", systemImage: "trash")
                .font(.system(size: 22, weight: .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
        }
        .buttonStyle(.glass)
        .disabled(isSubmitting || account.isCollectionBusy)
        .focused($focusedRow, equals: Self.removeRowKey)
        .accessibilityIdentifier("collectionPicker.remove")
    }

    /// Applies one choice; on success the picker closes, on failure the status rolls back here.
    private func apply(_ type: CollectionType?) {
        guard !isSubmitting else { return }
        Task {
            isSubmitting = true
            localMessage = nil
            let message = await account.setCollection(type)
            isSubmitting = false
            if let message {
                localMessage = message
            } else {
                dismiss()
            }
        }
    }

    /// Focuses the current status, or «Запланировано» when the release is in no collection.
    ///
    /// The assignment happens on the next run loop turn because the cover is often still animating in
    /// when the rows appear, and the focus engine drops requests made during the transition.
    private func takeDefaultFocus() {
        let target = account.collection?.rawValue ?? CollectionType.planned.rawValue
        Task {
            focusedRow = target
            try? await Task.sleep(for: .milliseconds(400))
            focusedRow = target
        }
    }
}
