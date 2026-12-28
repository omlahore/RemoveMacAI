import SwiftUI

struct ProView: View {
  @Environment(AppModel.self) private var model
  @State private var state = Pro.State()
  @State private var key = ""
  @State private var busy = false
  @State private var problem: String?
  @State private var macLimit = false
  @State private var cleanable: Int64 = 0
  private let forSale: Bool

  init(key: String = "", busy: Bool = false, problem: String? = nil, macLimit: Bool = false, forSale: Bool = Pro.forSale) {
    self.forSale = forSale
    _key = State(initialValue: key)
    _busy = State(initialValue: busy)
    _problem = State(initialValue: problem)
    _macLimit = State(initialValue: macLimit)
  }

  var body: some View {
    Group {
      if state.key == nil && forSale { sales } else { form }
    }
    .navigationTitle("RemoveMacAI Pro")
    .task(id: model.proState) {
      state = model.proState
      guard !SampleMode.active, state.key == nil, forSale else { return }
      cleanable = await Task.detached { Pro.sweepable(Pro.cleanable).reduce(0) { $0 + $1.bytes } }.value
    }
  }

  var sales: some View {
    GeometryReader { geometry in
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        Label {
          Text("RemoveMacAI Pro").font(.headline)
        } icon: {
          Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34)
        }
        Text("Keep your Mac the way you set it.").font(.system(size: 27, weight: .semibold))
          .fixedSize(horizontal: false, vertical: true)
        if ProLayout.sideBySide(geometry.size.width) {
          HStack(alignment: .top, spacing: 24) {
            pitch.frame(minWidth: 230, maxWidth: .infinity)
            plans.frame(width: 244)
          }
        } else {
          VStack(alignment: .leading, spacing: 24) { plans.frame(maxWidth: 360); pitch }
        }
        Divider()
        VStack(alignment: .leading, spacing: 10) {
          Text("Already bought it?").font(.callout.weight(.semibold))
          HStack(spacing: 10) {
            TextField("Paste your license key", text: $key).textFieldStyle(.roundedBorder)
            if busy { ProgressView().controlSize(.small) }
            Button("Activate") { activate() }.disabled(key.trimmed.isEmpty || busy)
          }
          Text("Activation checks your key with Polar.")
            .font(.caption).foregroundStyle(.secondary)
          if let problem { Text(problem).foregroundStyle(AppStyle.warning).textSelection(.enabled) }
          if macLimit {
            HStack(spacing: 16) {
              Link("Remove Old Activations", destination: Pro.activationsURL)
              Link("See Pro Team", destination: Pro.buyURL(from: "app-mac-limit"))
            }
            .buttonStyle(RoseLinkStyle())
          }
        }
        HStack(spacing: 6) {
          Text("I build RemoveMacAI on my own.").foregroundStyle(.secondary)
          Spacer()
          Link("Sponsor on GitHub", destination: URL(string: "https://github.com/sponsors/omlahore")!)
          .buttonStyle(RoseLinkStyle())
        }.font(.callout)
      }
      .padding(36).frame(maxWidth: 920, alignment: .leading).frame(maxWidth: .infinity)
    }.background(AppStyle.background)
    }
  }

  var pitch: some View {
    VStack(alignment: .leading, spacing: 24) {
      feature("Stops the knowledge graph", "Clear its personal records and block new entries. Pro checks again at login if macOS turns it back on.")
      feature("Fixes what updates reset", "At login, Pro reapplies settings an update reset. Profile changes still need your approval.")
      feature("Cleans up every Sunday", "The clean-up moves Xcode build data and device support, iPhone and iPad updates, and old macOS installers to the Trash. It never asks for your password.")
      if cleanable >= 500_000_000 {
        Text("This Mac has \(Term.size(cleanable)) of those files right now.").font(.callout.weight(.medium))
      }
      Text("Turn on the Pro features you want after activation.").font(.caption).foregroundStyle(.secondary)
    }
  }

  func feature(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(title).font(.system(size: 15, weight: .semibold))
      Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  var plans: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(spacing: 0) {
        Divider()
        plan("Lifetime", "$49", "once")
        Divider()
        plan("Yearly", "$19", "a year")
        Divider()
        plan("Monthly", "$2.99", "a month")
        Divider()
      }
      Text("Every plan covers up to three Macs.").font(.caption).foregroundStyle(.secondary)
      Link(destination: Pro.buyURL(from: "app")) {
        Text("Buy RemoveMacAI Pro").frame(maxWidth: .infinity)
      }.buttonStyle(PrimaryActionStyle(prominent: true))
      Text("Setting up Macs for a team? Pro Team covers 10 Macs for $99 a year.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  func plan(_ name: LocalizedStringKey, _ price: String, _ per: LocalizedStringKey) -> some View {
    HStack(spacing: 12) {
      Text(name).fontWeight(.medium)
      Spacer()
      HStack(alignment: .firstTextBaseline, spacing: 5) {
        Text(verbatim: price).font(.system(size: 20, weight: .medium)).monospacedDigit()
        Text(per).font(.caption).foregroundStyle(.secondary)
      }
    }
    .padding(.horizontal, 8).frame(minHeight: 44)
    .accessibilityElement(children: .combine)
  }

  var form: some View {
    Form {
      if state.key == nil {
        Section("License") {
          Text("RemoveMacAI Pro isn't on sale yet.").foregroundStyle(.secondary)
        }
        Section {
          Text("I make RemoveMacAI by myself in my spare time. If it was useful to you, you can sponsor it on GitHub.")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          Link("Sponsor on GitHub", destination: URL(string: "https://github.com/sponsors/omlahore")!)
          .buttonStyle(RoseLinkStyle())
        }
      } else if state.paused() {
        Section("Confirm Your Subscription") {
          Text("Pro is paused. Monthly keys are confirmed once a month, so RemoveMacAI can tell the subscription is still on.")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          Button("Confirm") { confirm() }
            .buttonStyle(PrimaryActionStyle()).disabled(busy)
          deactivate
          Text("RemoveMacAI asks Polar about the key only when you press Confirm.")
            .font(.caption).foregroundStyle(.secondary)
        }
      } else {
        Section("Keep It That Way") {
          Toggle("Put settings back after macOS updates", isOn: Binding(
            get: { state.watch },
            set: { on in change { Pro.setWatch(on) } }))
            .disabled(busy)
          Toggle("Clean up every Sunday", isOn: Binding(
            get: { !state.weeklyClean.isEmpty },
            set: { on in change { Pro.setWeeklyClean(on ? Pro.cleanable : []) } }))
            .disabled(busy)
          Text("The clean-up moves Xcode build data and device support, iPhone and iPad updates, and old macOS installers to the Trash. It never asks for your password.")
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Section {
          if let date = state.confirmBy {
            LabeledContent("Confirm again by", value: date.formatted(date: .abbreviated, time: .omitted))
            Text("Monthly keys need confirmation each month. Pro pauses when overdue. No automatic online license checks.")
              .font(.caption).foregroundStyle(.secondary)
            Button("Confirm") { confirm() }.disabled(busy)
          }
          deactivate
        }
      }
      if let problem {
        Section { Text(problem).foregroundStyle(AppStyle.warning).textSelection(.enabled) }
      }
    }
    .pageForm("RemoveMacAI Pro")
  }

  var deactivate: some View {
          Button("Deactivate on This Mac") {
            guard !SampleMode.active else { return }
            busy = true
            Task.detached {
              let error = Pro.deactivate()
              await MainActor.run { finish(error?.localizedDescription) }
            }
          }
          .disabled(busy)
  }

  func activate() {
    guard !SampleMode.active else { return }
    busy = true
    let entered = key
    Task.detached {
      let error = Pro.activate(entered)
      await MainActor.run {
        finish(error?.localizedDescription)
        macLimit = error == .full
      }
    }
  }

  func confirm() {
    guard !SampleMode.active else { return }
    busy = true
    Task.detached {
      let error = Pro.confirm()
      await MainActor.run { finish(error?.localizedDescription) }
    }
  }

  func change(_ body: @escaping @Sendable () -> String?) {
    guard !SampleMode.active else { return }
    busy = true
    Task.detached {
      let error = body()
      await MainActor.run { finish(error.map(localizedMessage)) }
    }
  }

  func finish(_ error: String?) {
    busy = false
    problem = error
    state = Pro.load()
    model.cachedPro = state
    if error == nil { key = "" }
  }
}
