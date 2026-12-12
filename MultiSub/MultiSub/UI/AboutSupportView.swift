//
//  AboutSupportView.swift
//  MultiSub
//
//  關於與支持:
//  - Section 1: Live free hosted AI usage stats (lines, videos, estimated USD & TWD cost)
//  - Section 2: Support MultiSub — strictly compliant with Apple App Store Review
//               Guideline 3.1.1 (zero external donation links/mentions under #if APP_STORE;
//               optional Buy Me a Coffee button only under #if !APP_STORE)
//  - Section 3: About MultiSub (version, MIT License, GitHub, Privacy Policy, credits)
//

import AppKit
import SwiftUI

@MainActor
struct AboutSupportView: View {
    @State private var usage: HostedUsageStats = HostedLLM.readUsage()

    private static let twdRate: Double = 32.0

    private static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version)（\(build)）"
    }

    private var formattedUSD: String {
        String(format: "US$%.4f", usage.totalCostUsd)
    }

    private var formattedTWD: String {
        let twd = usage.totalCostUsd * Self.twdRate
        if twd < 1.0 && twd > 0 {
            return String(format: "約 NT$%.1f", twd)
        }
        return "約 NT$\(Int(twd.rounded()))"
    }

    private var summarySentence: String {
        "自開始使用以來，MultiSub 免費 AI 已為你處理了 \(usage.totalLines.formatted()) 句字幕（\(usage.seenMovieIds.count) 部影片），累計約消耗 \(formattedUSD)（\(formattedTWD)）的 AI 費用。"
    }

    var body: some View {
        Form {
            usageSection
            supportSection
            aboutSection
        }
        .formStyle(.grouped)
        .onAppear {
            usage = HostedLLM.readUsage()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            usage = HostedLLM.readUsage()
        }
    }

    // MARK: - Section 1: Free AI Usage Stats

    private var usageSection: some View {
        Section("你的免費 AI 使用統計") {
            VStack(alignment: .leading, spacing: 14) {
                Text(summarySentence)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    metricCard(
                        title: "已處理字幕",
                        value: "\(usage.totalLines.formatted())",
                        footnote: "句"
                    )
                    metricCard(
                        title: "已觀看影片",
                        value: "\(usage.seenMovieIds.count)",
                        footnote: "部"
                    )
                    metricCard(
                        title: "累計 AI 費用",
                        value: formattedUSD,
                        footnote: formattedTWD
                    )
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func metricCard(title: String, value: String, footnote: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(footnote)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    // MARK: - Section 2: Support MultiSub (Guideline 3.1.1 Compliant)

    private var supportSection: some View {
        Section("支持 MultiSub") {
            #if !APP_STORE
            VStack(alignment: .leading, spacing: 12) {
                Text("MultiSub 內建的免費 AI 服務由作者個人支應 API 費用。如果這個小工具對你有幫助，歡迎依心意自由贊助，幫作者分擔一點 AI 成本。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    NSWorkspace.shared.open(AppIdentity.supportCoffeeURL)
                } label: {
                    HStack(spacing: 6) {
                        Text("請作者喝杯咖啡 ☕ (Buy Me a Coffee)")
                            .font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding(.vertical, 4)
            #else
            // TODO: Integrate StoreKit 2 Consumable Tip Jar Product IDs when App Store Connect Paid Apps agreement is active
            VStack(alignment: .leading, spacing: 8) {
                Text("感謝你使用 MultiSub！")
                    .font(.headline)
                Text("感謝你使用 MultiSub！Mac App Store 版本未來將透過 Apple 內購提供自由打賞支持選項。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
            #endif
        }
    }

    // MARK: - Section 3: About MultiSub

    private var aboutSection: some View {
        Section("關於 MultiSub") {
            LabeledContent("版本", value: Self.versionText)
            LabeledContent("授權條款", value: "MIT License")
            LabeledContent("原作者致謝", value: "snch1211")
            if let url = MultiSubLinks.sourceCode {
                Link("原始碼（GitHub）", destination: url)
            }
            if let url = MultiSubLinks.issues {
                Link("回報問題", destination: url)
            }
            if let url = MultiSubLinks.privacyPolicy {
                Link("隱私權政策", destination: url)
            }
        }
    }
}
