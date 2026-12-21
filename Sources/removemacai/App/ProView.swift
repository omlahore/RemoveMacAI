import SwiftUI

struct ProView: View {
  @State private var state = Pro.load()
  @State private var key = ""
  @State private var busy = false
  @State private var problem: String?
  @State private var cleanable: Int64 = 0

  var body: some View {
    Group {
      if state.key == nil && Pro.forSale { sales } else { form }
    }
    .navigationTitle("RemoveMacAI Pro")
    .task {
      guard state.key == nil, Pro.forSale else { return }
      cleanable = await Task.detached { Pro.sweepable(Pro.cleanable).reduce(0) { $0 + $1.bytes } }.value
    }
  }

  /// Before buying: what Pro does, the prices, and the key field.
  var sales: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .top, spacing: 28) { pitch.frame(width: 380); plans.frame(width: 280) }
          VStack(alignment: .leading, spacing: 22) { pitch; plans }
        }
        Divider()
        VStack(alignment: .leading, spacing: 8) {
          HStack(spacing: 10) {
            Text("Already bought it?").font(.callout.weight(.semibold))
            TextField("Paste your license key", text: $key).textFieldStyle(.roundedBorder).frame(maxWidth: 380)
            Button("Activate") { activate() }.disabled(key.trimmed.isEmpty || busy)
          }
          Text("RemoveMacAI asks Polar about the key only when you press Activate.")
            .font(.caption).foregroundStyle(.secondary)
          if let problem { Text(problem).foregroundStyle(.orange).textSelection(.enabled) }
        }
        HStack(spacing: 6) {
          Text("I build RemoveMacAI on my own.").foregroundStyle(.secondary)
          Link("Sponsor on GitHub", destination: URL(string: "https://github.com/sponsors/omlahore")!)
        }
        .font(.callout)
      }
      .padding(28)
      .frame(maxWidth: 860, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
  }

  var pitch: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Pro puts back what macOS updates undo.").font(.largeTitle.weight(.bold))
        .fixedSize(horizontal: false, vertical: true)
      Text("Pro keeps your Mac the way you set it up. After a macOS update it puts back the settings the update reset, and every Sunday it moves files that rebuild themselves to the Trash.")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        .padding(.top, 10).padding(.bottom, 8)
      feature("point.3.connected.trianglepath.dotted", GraphPicture.people, "Stops the knowledge graph",
              "Deletes the people, conversations and places macOS has logged, and checks again every time you log in.", tag: "New in 1.4")
      Divider()
      feature("arrow.uturn.backward", GraphPicture.conversations, "Fixes what updates reset",
              "When a macOS update turns one of your settings back on, Pro turns it off again.")
      Divider()
      feature("trash", GraphPicture.facts, "Cleans up every Sunday",
              "Moves Xcode build data, iPhone and iPad updates and old macOS installers to the Trash, where you can still get them back.",
              extra: cleanable >= 500_000_000 ? String(localized: "This Mac has \(Term.size(cleanable)) of those files right now.") : nil)
    }
  }

  func feature(_ symbol: String, _ color: Color, _ title: LocalizedStringKey, _ detail: LocalizedStringKey,
               tag: LocalizedStringKey? = nil, extra: String? = nil) -> some View {
    HStack(alignment: .top, spacing: 14) {
      Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
        .frame(width: 32, height: 32).background(RoundedRectangle(cornerRadius: 8).fill(color))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 8) {
          Text(title).font(.headline)
          if let tag {
            Text(tag).font(.caption.weight(.semibold)).foregroundStyle(.tint)
              .padding(.horizontal, 6).padding(.vertical, 1)
              .background(RoundedRectangle(cornerRadius: 5).fill(.tint.opacity(0.14)))
          }
        }
        Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        if let extra { Text(extra).font(.callout.weight(.medium)) }
      }
    }
    .padding(.vertical, 14)
  }

  var plans: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(spacing: 0) {
        plan("Lifetime", "$49", "once", note: "Pay once, keep it", highlighted: true)
        Divider()
        plan("Yearly", "$19", "a year")
        Divider()
        plan("Monthly", "$2.99", "a month")
      }
      .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5))
      Text("Every plan covers up to three Macs.").font(.caption).foregroundStyle(.secondary)
      Link(destination: Pro.buyURL(from: "app")) {
        Text("Buy RemoveMacAI Pro").frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent).controlSize(.large)
      Text("Setting up Macs for a team? Pro Team covers 10 Macs for $99 a year.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  func plan(_ name: LocalizedStringKey, _ price: String, _ per: LocalizedStringKey,
            note: LocalizedStringKey? = nil, highlighted: Bool = false) -> some View {
    HStack(alignment: .center, spacing: 10) {
      VStack(alignment: .leading, spacing: 1) {
        Text(name).font(.body.weight(.semibold))
        if let note { Text(note).font(.caption).foregroundStyle(.tint) }
      }
      Spacer()
      Text(verbatim: price).font(.title2.weight(.bold)).monospacedDigit()
      Text(per).font(.caption).foregroundStyle(.secondary).frame(width: 56, alignment: .leading)
    }
    .padding(.horizontal, 14).padding(.vertical, 12)
    .background(highlighted ? Color.indigo.opacity(0.08) : .clear)
  }

  var form: some View {
    Form {
      Section {
        Text("Pro keeps your Mac the way you set it up. After a macOS update it puts back the settings the update reset, and every Sunday it moves files that rebuild themselves to the Trash.")
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        if state.key == nil && Pro.forSale {
          if cleanable >= 500_000_000 {
            Text("This Mac has \(Term.size(cleanable)) of those files right now.").bold()
          }
          HStack {
            Text("$49 once, $19 a year or $2.99 a month, for up to three Macs")
              .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Link("Get RemoveMacAI Pro", destination: Pro.buyURL(from: "app"))
              .buttonStyle(.borderedProminent)
          }
        }
      }
      if state.key == nil {
        Section("License") {
          if Pro.forSale {
            HStack {
              TextField("License key", text: $key).textFieldStyle(.roundedBorder)
              Button("Activate") { activate() }
                .disabled(key.trimmed.isEmpty || busy)
            }
            Text("RemoveMacAI asks Polar about the key only when you press Activate.")
              .font(.caption).foregroundStyle(.secondary)
          } else {
            Text("RemoveMacAI Pro isn't on sale yet.").foregroundStyle(.secondary)
          }
        }
        Section {
          Text("I make RemoveMacAI by myself in my spare time. If it was useful to you, you can sponsor it on GitHub.")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          Link("Sponsor on GitHub", destination: URL(string: "https://github.com/sponsors/omlahore")!)
        }
      } else if state.paused() {
        Section("Confirm Your Subscription") {
          Text("Pro is paused. Monthly keys are confirmed once a month, so RemoveMacAI can tell the subscription is still on.")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
          Button("Confirm") { confirm() }
            .disabled(busy)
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
          }
          Button("Deactivate on This Mac") {
            busy = true
            Task.detached {
              let error = Pro.deactivate()
              await MainActor.run { finish(error?.localizedDescription) }
            }
          }
          .disabled(busy)
        }
      }
      if let problem {
        Section { Text(problem).foregroundStyle(.orange).textSelection(.enabled) }
      }
    }
    .formStyle(.grouped)
  }

  func activate() {
    busy = true
    let entered = key
    Task.detached {
      let error = Pro.activate(entered)
      await MainActor.run { finish(error?.localizedDescription) }
    }
  }

  func confirm() {
    busy = true
    Task.detached {
      let error = Pro.confirm()
      await MainActor.run { finish(error?.localizedDescription) }
    }
  }

  func change(_ body: @escaping @Sendable () -> String?) {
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
    if error == nil { key = "" }
  }
}
