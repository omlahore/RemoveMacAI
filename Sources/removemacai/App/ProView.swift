import SwiftUI

struct ProView: View {
  @State private var state = Pro.load()
  @State private var key = ""
  @State private var busy = false
  @State private var problem: String?
  @State private var cleanable: Int64 = 0

  var body: some View {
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
            Text("$39 once, $19 a year or $2.99 a month, for up to three Macs")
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
          Toggle("Clean up every Sunday", isOn: Binding(
            get: { !state.weeklyClean.isEmpty },
            set: { on in change { Pro.setWeeklyClean(on ? Pro.cleanable : []) } }))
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
    .navigationTitle("RemoveMacAI Pro")
    .task {
      guard state.key == nil, Pro.forSale else { return }
      cleanable = await Task.detached { Pro.sweepable(Pro.cleanable).reduce(0) { $0 + $1.bytes } }.value
    }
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

  func change(_ body: () -> String?) {
    problem = body().map(localizedMessage)
    state = Pro.load()
  }

  func finish(_ error: String?) {
    busy = false
    problem = error
    state = Pro.load()
    if error == nil { key = "" }
  }
}
