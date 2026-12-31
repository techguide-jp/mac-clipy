import SwiftUI

struct HistoryPopupView: View {
    @Bindable var model: HistoryPopupModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 10) {
            header
            filters
            contentFilters
            resultsList
            if model.sequence.isSelecting {
                selectionBar
            }
        }
        .padding(14)
        .frame(width: 520, height: 460)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .background(
            KeyboardEventBridge { event, isTextEditing, hasMarkedText in
                HistoryPopupKeyAction.handle(
                    event: event,
                    isTextEditing: isTextEditing,
                    hasMarkedText: hasMarkedText,
                    model: model
                )
            }
        )
        .onAppear {
            focusSearch()
        }
        .onChange(of: model.query) {
            model.selectedRow = 0
            model.refresh()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            TextField(L10n.tr("historyPopup.searchPlaceholder"), text: $model.query)
                .textFieldStyle(.roundedBorder)
                .focused($searchFocused)
                .onChange(of: model.presentationRevision) {
                    focusSearch()
                }

            Button {
                model.requestHelp()
            } label: {
                Image(systemName: "questionmark.circle")
                    .accessibilityLabel(L10n.tr("button.keyboardHelp"))
            }
            .buttonStyle(.bordered)
            .help(L10n.tr("button.keyboardHelp"))

            Button {
                model.requestSettings()
            } label: {
                Image(systemName: "gearshape")
                    .accessibilityLabel(L10n.tr("button.settings"))
            }
            .buttonStyle(.bordered)
            .help(L10n.tr("button.settings"))
        }
    }

    private var filters: some View {
        HStack(spacing: 10) {
            Picker(selection: Binding(get: { model.mode }, set: { model.selectMode($0) })) {
                Text(L10n.tr("historyPopup.filter.all")).tag(HistoryPopupModel.Mode.all)
                Text(L10n.tr("historyPopup.filter.favorites")).tag(HistoryPopupModel.Mode.favorites)
            } label: {
                Text(L10n.tr("historyPopup.filter.title"))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .disabled(model.sequence.isSelecting)

            Spacer(minLength: 0)
            if model.mode == .favorites {
                folderPicker
            } else {
                sequenceControls
            }
        }
    }

    private var folderPicker: some View {
        Picker(selection: Binding(get: { model.folderFilter }, set: { model.selectFolderFilter($0) })) {
            Text(L10n.tr("historyPopup.folders.all")).tag(FavoriteFolderFilter.all)
            if model.showsUnclassifiedFolder {
                Text(L10n.tr("historyPopup.folders.unclassified")).tag(FavoriteFolderFilter.unclassified)
            }
            ForEach(model.folders) { folder in
                Text(verbatim: folder.name).tag(FavoriteFolderFilter.folder(folder.id))
            }
        } label: {
            Text(L10n.tr("historyPopup.folders.title"))
        }
    }

    private var contentFilters: some View {
        HStack(spacing: 4) {
            ForEach(HistoryContentFilter.allCases, id: \.self) { filter in
                if filter != .image || model.mode == .all {
                    let active = filter == model.contentFilter
                    Button {
                        model.selectContentFilter(filter)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: filter.symbol)
                                .accessibilityHidden(true)
                            Text(verbatim: filter.title)
                        }
                        .lineLimit(1)
                        .font(.system(size: 12, weight: active ? .semibold : .regular))
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .foregroundStyle(active ? Color.accentColor : Color.primary)
                        .background(active ? Color.accentColor.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.tr("history.kind.title"))
    }

    @ViewBuilder private var sequenceControls: some View {
        if model.sequence.isSelecting {
            Text(L10n.tr("sequence.selectHint"))
                .font(.callout)
                .foregroundStyle(.secondary)
            Button(L10n.tr("button.cancel"), action: model.sequence.discardDraft)
        } else if !model.sequence.pendingIDs.isEmpty {
            Text(L10n.tr("sequence.remaining", model.sequence.pendingIDs.count, SequenceShortcut.displayName))
                .font(.callout)
                .monospacedDigit()
            Button(L10n.tr("sequence.stopShort"), action: model.sequence.cancel)
        } else {
            Button(action: model.sequence.begin) {
                Label(L10n.tr("sequence.begin"), systemImage: "list.number")
            }
            .disabled(model.results.isEmpty)
        }
    }

    private var selectionBar: some View {
        @Bindable var sequence = model.sequence
        return HStack(spacing: 10) {
            Picker(selection: $sequence.order) {
                Text(L10n.tr("sequence.copied")).tag(PasteSequence.Order.copied)
                Text(L10n.tr("sequence.selected")).tag(PasteSequence.Order.selected)
            } label: {
                Text(L10n.tr("sequence.order"))
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 0)
            Text(L10n.tr("sequence.shortcut", SequenceShortcut.displayName))
                .font(.callout)
                .foregroundStyle(.secondary)
            Button(L10n.tr("sequence.start", sequence.selectedIDs.count), action: model.startSequence)
                .buttonStyle(.borderedProminent)
                .disabled(sequence.selectedIDs.isEmpty)
                .help(L10n.tr("sequence.startHint"))
        }
    }

    private var resultsList: some View {
        let results = model.results
        let orderedIDs = model.sequenceIDs

        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    if results.isEmpty {
                        Text(L10n.tr("historyPopup.noMatches"))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 210)
                    } else {
                        ForEach(results.indices, id: \.self) { row in
                            let result = results[row]
                            HistoryPopupRow(
                                result: result,
                                isSelected: row == model.selectedRow,
                                isSelecting: model.sequence.isSelecting,
                                number: orderedIDs.firstIndex(of: result.item.id).map { $0 + 1 },
                                imageURL: model.imageURL(for: result.item),
                                onChoose: {
                                    model.chooseItem(id: result.id)
                                },
                                onToggleFavorite: {
                                    model.toggleFavorite(id: result.id)
                                }
                            )
                        }
                    }
                }
            }
            .onChange(of: model.selectedRow) {
                guard !model.results.isEmpty else {
                    return
                }

                withAnimation(.snappy(duration: 0.12)) {
                    proxy.scrollTo(model.selectedRow, anchor: .center)
                }
            }
            .onChange(of: model.revision) {
                guard !model.results.isEmpty else {
                    return
                }

                proxy.scrollTo(model.selectedRow, anchor: .center)
            }
        }
    }

    private func focusSearch() {
        searchFocused = false
        Task { @MainActor in
            await Task.yield()
            searchFocused = true
        }
    }
}

private extension HistoryContentFilter {
    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .url: "link"
        case .email: "envelope"
        case .phone: "phone"
        case .image: "photo"
        }
    }
}

private struct HistoryPopupRow: View {
    let result: HistoryPopupResult
    let isSelected: Bool
    let isSelecting: Bool
    let number: Int?
    let imageURL: URL?
    let onChoose: () -> Void
    let onToggleFavorite: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let number {
                Text(verbatim: String(number))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.accentColor, in: Circle())
                    .accessibilityLabel(L10n.tr("sequence.number", number))
            } else if isSelecting {
                Image(systemName: "circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 24)
            }
            if let imageURL {
                HistoryThumbnail(url: imageURL)
                    .id(imageURL)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let image = result.item.image {
                    HStack(spacing: 6) {
                        Label(L10n.tr("history.kind.image"), systemImage: "photo")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                        Text(verbatim: image.format.rawValue.uppercased())
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Text(L10n.tr("history.image.dimensions", image.width, image.height))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: result.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                }

                if let detail = result.detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if let folderNames = result.folderNames {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "folder.fill")
                        Text(verbatim: ListFormatter.localizedString(byJoining: folderNames))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            if imageURL == nil, !isSelecting {
                Button {
                    onToggleFavorite()
                } label: {
                    Image(systemName: result.favorite == nil ? "star" : "star.fill")
                        .symbolRenderingMode(.monochrome)
                        .foregroundColor(result.favorite == nil ? .secondary : .yellow)
                        .accessibilityLabel(L10n.tr("favorites.toggle"))
                }
                .buttonStyle(.plain)
                .help(L10n.tr("favorites.toggle"))
            }
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.26) : Color.clear)
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor.opacity(0.38), lineWidth: 1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture(perform: onChoose)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.default, onChoose)
    }
}

private struct HistoryThumbnail: View {
    let url: URL
    @State private var thumbnail: CGImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(decorative: thumbnail, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 68, height: 48)
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .padding(.vertical, 4)
        .accessibilityHidden(true)
        .task {
            thumbnail = await ClipboardThumbnailLoader.shared.load(url)
        }
    }
}
