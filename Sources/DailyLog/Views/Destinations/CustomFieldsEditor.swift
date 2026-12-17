import SwiftUI

struct CustomFieldsEditor: View {
    @Binding var fields: [CustomFieldDef]
    @State private var optionTexts: [UUID: String] = [:]
    @State private var editedKeys: Set<UUID> = []
    @State private var newFieldIDs: Set<UUID> = []

    var body: some View {
        let issues = DestinationFormLogic.fieldIssues(fields)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                DestinationCaption("Extra details captured on each task. Up to \(CustomFieldDef.maxCount) fields.")
                Spacer(minLength: 8)
                Button {
                    addField()
                } label: {
                    Text("Add Field")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(fields.count >= CustomFieldDef.maxCount ? GalleryTheme.mutedInk : GalleryTheme.ink)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(fields.count >= CustomFieldDef.maxCount)
                .help("Add a custom field")
            }

            if fields.isEmpty {
                DestinationCaption("No custom fields.")
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(fields.enumerated()), id: \.element.id) { index, field in
                        fieldEditor(field, issues: issues[field.id] ?? [])
                        if index < fields.count - 1 {
                            HairlineDivider(color: GalleryTheme.rowHairline)
                        }
                    }
                }
            }

            DestinationCaption(
                "Custom fields feed on-device extraction, review rows, webhook {{key}} tokens and file output, but are NOT sent to the Daily Log API."
            )
        }
    }

    @ViewBuilder
    private func fieldEditor(_ field: CustomFieldDef, issues: [String]) -> some View {
        let id = field.id
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    DestinationFieldLabel("Label")
                    TextField("Category", text: labelBinding(id: id))
                        .destinationField()
                }
                VStack(alignment: .leading, spacing: 4) {
                    DestinationFieldLabel("Key")
                    TextField("category", text: keyBinding(id: id))
                        .destinationField()
                }
                Button {
                    removeField(id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(GalleryTheme.mutedInk)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Remove field")
            }

            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    DestinationFieldLabel("Options")
                    TextField("Comma-separated, optional", text: optionsBinding(id: id))
                        .destinationField()
                }
                VStack(alignment: .leading, spacing: 4) {
                    DestinationFieldLabel("Default")
                    TextField("Optional", text: defaultValueBinding(id: id))
                        .destinationField()
                }
            }

            ForEach(issues, id: \.self) { message in
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(GalleryTheme.blockedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }

    private func index(of id: UUID) -> Int? {
        fields.firstIndex { $0.id == id }
    }

    private func labelBinding(id: UUID) -> Binding<String> {
        Binding(
            get: { fields.first { $0.id == id }?.label ?? "" },
            set: { newValue in
                guard let idx = index(of: id) else { return }
                let previousLabel = fields[idx].label
                fields[idx].key = DestinationFormLogic.keyAfterLabelEdit(
                    previousLabel: previousLabel,
                    currentKey: fields[idx].key,
                    newLabel: newValue,
                    isNewField: newFieldIDs.contains(id),
                    manuallyEditedKey: editedKeys.contains(id)
                )
                fields[idx].label = newValue
            }
        )
    }

    private func keyBinding(id: UUID) -> Binding<String> {
        Binding(
            get: { fields.first { $0.id == id }?.key ?? "" },
            set: { newValue in
                guard let idx = index(of: id) else { return }
                fields[idx].key = newValue
                if newValue.isEmpty {
                    editedKeys.remove(id)
                } else {
                    editedKeys.insert(id)
                }
            }
        )
    }

    private func optionsBinding(id: UUID) -> Binding<String> {
        Binding(
            get: {
                if let raw = optionTexts[id] { return raw }
                return fields.first { $0.id == id }?.options.joined(separator: ", ") ?? ""
            },
            set: { newValue in
                optionTexts[id] = newValue
                guard let idx = index(of: id) else { return }
                fields[idx].options = DestinationFormLogic.parseOptions(newValue)
            }
        )
    }

    private func defaultValueBinding(id: UUID) -> Binding<String> {
        Binding(
            get: { fields.first { $0.id == id }?.defaultValue ?? "" },
            set: { newValue in
                guard let idx = index(of: id) else { return }
                fields[idx].defaultValue = newValue
            }
        )
    }

    private func addField() {
        guard fields.count < CustomFieldDef.maxCount else { return }
        let field = CustomFieldDef(key: "", label: "")
        fields.append(field)
        newFieldIDs.insert(field.id)
        optionTexts[field.id] = ""
    }

    private func removeField(_ id: UUID) {
        fields.removeAll { $0.id == id }
        optionTexts[id] = nil
        editedKeys.remove(id)
        newFieldIDs.remove(id)
    }
}
