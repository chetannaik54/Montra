import SwiftUI

struct NetWorthView: View {
    let env: AppEnvironment
    @State private var vm: NetWorthViewModel
    @State private var showAsset = false
    @State private var showLiability = false
    @State private var editingAsset: Asset?
    @State private var editingLiability: Liability?
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: NetWorthViewModel(store: env.store)) }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading) {
                    Text("Net Worth").font(.subheadline).foregroundStyle(.secondary)
                    MoneyText(amount: vm.netWorth.net, currencyCode: vm.currencyCode).font(.largeTitle.bold())
                        .foregroundStyle(vm.netWorth.net < 0 ? .red : .primary)
                }.accessibilityElement(children: .combine)
                LabeledContent("Total assets") { MoneyText(amount: vm.netWorth.totalAssets, currencyCode: vm.currencyCode) }
                LabeledContent("Total liabilities") { MoneyText(amount: vm.netWorth.totalLiabilities, currencyCode: vm.currencyCode) }
            }
            Section("Breakdown") {
                LabeledContent("Accounts (positive)") { MoneyText(amount: vm.netWorth.accountAssets, currencyCode: vm.currencyCode) }
                LabeledContent("Other assets") { MoneyText(amount: vm.netWorth.otherAssets, currencyCode: vm.currencyCode) }
                LabeledContent("Cards & overdrafts") { MoneyText(amount: vm.netWorth.accountLiabilities, currencyCode: vm.currencyCode) }
                LabeledContent("Loans outstanding") { MoneyText(amount: vm.netWorth.loanOutstanding, currencyCode: vm.currencyCode) }
                LabeledContent("Other liabilities") { MoneyText(amount: vm.netWorth.otherLiabilities, currencyCode: vm.currencyCode) }
            }
            Section("Assets") {
                ForEach(vm.assets) { a in
                    Button { editingAsset = a } label: {
                        HStack { Image(systemName: a.type.icon).accessibilityHidden(true); Text(a.name); Spacer(); MoneyText(amount: a.currentValue, currencyCode: vm.currencyCode) }
                            .accessibilityElement(children: .combine)
                    }.buttonStyle(.plain)
                    .swipeActions { Button(role: .destructive) { vm.delete(a) } label: { Label("Delete", systemImage: "trash") } }
                }
                Button { showAsset = true } label: { Label("Add Asset", systemImage: "plus.circle") }.accessibilityIdentifier("addAssetButton")
            }
            Section("Liabilities") {
                ForEach(vm.liabilities) { l in
                    Button { editingLiability = l } label: {
                        HStack { Text(l.name); Spacer(); MoneyText(amount: l.outstandingAmount, currencyCode: vm.currencyCode) }.accessibilityElement(children: .combine)
                    }.buttonStyle(.plain)
                    .swipeActions { Button(role: .destructive) { vm.delete(l) } label: { Label("Delete", systemImage: "trash") } }
                }
                Button { showLiability = true } label: { Label("Add Liability", systemImage: "plus.circle") }
            }
        }
        .navigationTitle("Net Worth")
        .sheet(isPresented: $showAsset) { AssetFormView(env: env) }
        .sheet(item: $editingAsset) { AssetFormView(env: env, editing: $0) }
        .sheet(isPresented: $showLiability) { LiabilityFormView(env: env) }
        .sheet(item: $editingLiability) { LiabilityFormView(env: env, editing: $0) }
        .task(id: env.store.changeToken) { vm.reload() }
        .errorAlert($vm.errorMessage)
    }
}

struct AssetFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: AssetFormViewModel
    init(env: AppEnvironment, editing: Asset? = nil) { self.env = env; _vm = State(initialValue: AssetFormViewModel(store: env.store, editing: editing)) }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $vm.name).accessibilityIdentifier("assetName")
                Picker("Type", selection: $vm.type) { ForEach(AssetType.allCases) { Text($0.title).tag($0) } }
                HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Current value", text: $vm.valueText).keyboardType(.decimalPad).accessibilityIdentifier("assetValue") }
                HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Amount invested / cost", text: $vm.costText).keyboardType(.decimalPad) }
                TextField("Notes", text: $vm.notes, axis: .vertical)
            }
            .navigationTitle(vm.editing == nil ? "New Asset" : "Edit Asset").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveAsset") }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

struct LiabilityFormView: View {
    let env: AppEnvironment
    @Environment(\.dismiss) private var dismiss
    @State private var vm: LiabilityFormViewModel
    init(env: AppEnvironment, editing: Liability? = nil) { self.env = env; _vm = State(initialValue: LiabilityFormViewModel(store: env.store, editing: editing)) }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $vm.name)
                Picker("Type", selection: $vm.type) { ForEach(LiabilityType.allCases) { Text($0.title).tag($0) } }
                HStack { Text(vm.currencyCode).foregroundStyle(.secondary); TextField("Amount owed", text: $vm.amountText).keyboardType(.decimalPad) }
                HStack { TextField("Interest rate (optional)", text: $vm.rateText).keyboardType(.decimalPad); Text("% p.a.").foregroundStyle(.secondary) }
            }
            .navigationTitle(vm.editing == nil ? "New Liability" : "Edit Liability").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { if vm.save() { dismiss() } }.accessibilityIdentifier("saveLiability") }
            }
            .errorAlert($vm.errorMessage)
        }
    }
}

@MainActor @Observable
final class ExportViewModel {
    private let store: MontraStore
    var range: ExportRange = .thisMonth
    var fileURL: URL?
    var errorMessage: String?
    init(store: MontraStore) { self.store = store }
    func makeCSV() { build { try ExportService.writeCSV(context: store.context, range: range) } }
    func makePDF() { build { try ExportService.writePDF(context: store.context, range: range, currencyCode: store.currencyCode) } }
    private func build(_ work: () throws -> URL) { do { fileURL = try work() } catch { errorMessage = error.localizedDescription } }
}

struct ExportView: View {
    let env: AppEnvironment
    @State private var vm: ExportViewModel
    init(env: AppEnvironment) { self.env = env; _vm = State(initialValue: ExportViewModel(store: env.store)) }
    var body: some View {
        Form {
            Picker("Period", selection: $vm.range) { ForEach(ExportRange.allCases) { Text($0.title).tag($0) } }
                .onChange(of: vm.range) { _, _ in vm.fileURL = nil }
            Section {
                Button("Create CSV") { vm.makeCSV() }.accessibilityIdentifier("createCSV")
                Button("Create PDF Report") { vm.makePDF() }.accessibilityIdentifier("createPDF")
            } footer: { Text("Files are created on this device. Share them wherever you choose; Montra never uploads anything.") }
            if let url = vm.fileURL {
                Section("Ready") { ShareLink(item: url) { Label(url.lastPathComponent, systemImage: "square.and.arrow.up") }.accessibilityIdentifier("shareExport") }
            }
        }
        .navigationTitle("Export")
        .errorAlert($vm.errorMessage)
    }
}
