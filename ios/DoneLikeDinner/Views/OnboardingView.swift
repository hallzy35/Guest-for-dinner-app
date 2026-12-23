import SwiftUI
import DinnerKit

/// Three short pages: what it does, what's private and what's shared, and your name.
struct OnboardingView: View {
    @Environment(DinnerStore.self) private var store
    @State private var page = 0
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        ZStack {
            Palette.forest.ignoresSafeArea()
            VStack(spacing: 0) {
                TabView(selection: $page) {
                    welcome.tag(0)
                    howItWorks.tag(1)
                    yourName.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .interactive))

                Button(action: next) {
                    Text(page < 2 ? "Continue" : "Start planning")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Capsule().fill(Palette.campfire))
                        .foregroundStyle(Palette.forest)
                }
                .accessibilityIdentifier("onboarding.next")
                .padding(.horizontal, 28)
                .padding(.bottom, 20)
            }
            .frame(maxWidth: 560)
        }
        .foregroundStyle(Palette.birch)
        .preferredColorScheme(.dark)
    }

    private func next() {
        if page < 2 {
            withAnimation { page += 1 }
        } else {
            store.profile.authorName = name.trimmingCharacters(in: .whitespaces)
            store.profile.hasOnboarded = true
            store.profile.save()
            Task { await store.updateMyCredits() }
        }
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            Spacer()
            BrandMark(size: 120).shadow(color: .black.opacity(0.3), radius: 20, y: 10)
            Text("Done Like Dinner").font(.system(size: 38, weight: .semibold, design: .serif))
            Text("Remember who came, what you served, and what everyone can’t eat. Then plan the next one in minutes.")
                .font(.title3).multilineTextAlignment(.center).opacity(0.85).padding(.horizontal, 32)
            Spacer()
            Spacer()
        }
    }

    private var howItWorks: some View {
        VStack(alignment: .leading, spacing: 26) {
            Spacer()
            Text("How it works").font(.system(size: 32, weight: .semibold, design: .serif))
            Point(symbol: "lock.fill", title: "Your guests and dinners are yours",
                  text: "Kept in your iCloud, on all your devices. No one else sees them.")
            Point(symbol: "book.closed.fill", title: "Recipes are the family’s",
                  text: "Everyone using the app shares one recipe book. Add yours from any phone; only you can change the ones you add.")
            Point(symbol: "exclamationmark.triangle.fill", title: "Allergies are checked as you plan",
                  text: "Pick the guests and the app flags dishes that clash, and ones they’ve had before.")
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
    }

    private var yourName: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "person.crop.circle.badge.checkmark").font(.system(size: 60, weight: .light)).foregroundStyle(Palette.campfire)
            Text("What should the family call you?").font(.system(size: 28, weight: .semibold, design: .serif)).multilineTextAlignment(.center)
            TextField("", text: $name, prompt: Text("Your first name").foregroundStyle(Palette.birch.opacity(0.5)))
                .focused($nameFocused)
                .textContentType(.givenName)
                .submitLabel(.done)
                .onSubmit(next)
                .font(.title3)
                .multilineTextAlignment(.center)
                .padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.1)))
                .padding(.horizontal, 40)
                .accessibilityIdentifier("onboarding.name")
            Text("It’s shown on the recipes you add. You can change it in Settings.")
                .font(.footnote).opacity(0.7).multilineTextAlignment(.center).padding(.horizontal, 40)
            Spacer()
            Spacer()
        }
        .onAppear { name = store.profile.authorName }
    }

    private struct Point: View {
        let symbol: String, title: String, text: String
        var body: some View {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: symbol).font(.title2).foregroundStyle(Palette.campfire).frame(width: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(text).font(.subheadline).opacity(0.8).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
