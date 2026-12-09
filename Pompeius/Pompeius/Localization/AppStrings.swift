import Foundation
import PompeiusCore

/// ユーザーが設定メニューから切替可能な言語モード（初期値はOS設定に自動追従）
enum AppLanguageSetting: String, CaseIterable, Identifiable {
    case system
    case english
    case japanese

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system:   return "Auto (OS)"
        case .english:  return "English"
        case .japanese: return "日本語"
        }
    }

    var resolved: ResolvedLanguage {
        switch self {
        case .english:
            return .en
        case .japanese:
            return .ja
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.hasPrefix("ja") ? .ja : .en
        }
    }
}

enum ResolvedLanguage: String, Equatable {
    case en
    case ja
}

/// 英語（Base）＋日本語の多言語UI＆戦況ログ整形層（将来の欧州言語追加時はここ＋Localizable.xcstringsへ列追加）
struct AppStrings {
    let lang: ResolvedLanguage
    var isEN: Bool { lang == .en }

    func t(_ en: String, _ ja: String) -> String {
        isEN ? en : ja
    }

    // MARK: - Navigation & Steps (5-Step Coffee-Table War Council)
    var step1Title: String { t("1. Intel", "1. 戦場・偵察") }
    var step2Title: String { t("2. Forces", "2. 軍備・予算") }
    var step3Title: String { t("3. Command", "3. 軍団・将官") }
    var step4Title: String { t("4. Deploy", "4. 布陣・作戦") }
    var step5Title: String { t("5. Brief", "5. 最終確認") }
    var nextLabel: String { t("Next →", "次へ →") }
    var startBattleShort: String { t("Deploy ⚔", "布陣へ ⚔") }
    var startBattleFull: String { t("TAKE THE FIELD (STANDOFF)", "戦場へ布陣（対陣開始）") }
    var overBudgetLabel: String { t("OVER BUDGET", "予算超過のため出撃不可") }
    var missingLeaderLabel: String { t("CORPS LEADER MISSING", "軍団長不在のため出撃不可") }

    func signalButtonTitle(_ kind: EraSignalKind) -> String {
        switch kind {
        case .tuba:    return t("SOUND TUBA — LAUNCH BATTLE PLAN", "軍用ラッパを吹く（全軍作戦開始）")
        case .horagai: return t("BLOW CONCH — LAUNCH BATTLE PLAN", "法螺貝を鳴らす（全軍作戦開始）")
        case .horn:    return t("SOUND WAR HORN — LAUNCH BATTLE PLAN", "戦角笛を吹く（全軍作戦開始）")
        }
    }

    func signalShortName(_ kind: EraSignalKind) -> String {
        switch kind {
        case .tuba:    return t("Tuba", "軍用ラッパ")
        case .horagai: return t("Conch Shell", "法螺貝")
        case .horn:    return t("War Horn", "戦角笛")
        }
    }

    // MARK: - Scenario / Catalog / Formation / Weather / Order Localization

    func scenarioTitle(_ scenario: ScenarioPackage) -> String {
        switch scenario.id {
        case "pharsalus_roman_v1":
            return t("Pharsalus Plain Exercise (Roman Era)", "ファルサルス平原演習（古代ローマ期）")
        case "sekigahara_sengoku_v1":
            return t("Sekigahara Fog & Rain (Sengoku Era)", "関ヶ原・霧雨合戦演習（戦国期）")
        default:
            return scenario.title
        }
    }

    func scenarioShortTitle(_ scenario: ScenarioPackage) -> String {
        switch scenario.id {
        case "pharsalus_roman_v1":
            return t("Pharsalus (Roman)", "ファルサルス演習")
        case "sekigahara_sengoku_v1":
            return t("Sekigahara (Sengoku)", "関ヶ原・霧雨演習")
        default:
            return scenario.title
        }
    }

    func archetypeName(_ arch: UnitArchetype) -> String {
        switch arch.id {
        case "roman_legionary":    return t("Roman Heavy Legionary", "ローマ重装軍団兵")
        case "auxiliary_light":    return t("Auxilia Light Infantry", "補助軽装歩兵（雑兵）")
        case "phalanx_pikemen":    return t("Phalanx Pikemen", "長槍ファランクス")
        case "cretan_archers":     return t("Cretan Archers", "クレタ弓兵隊")
        case "numidian_light_cav": return t("Numidian Light Cavalry", "ヌミディア軽騎兵")
        case "heavy_cavalry":      return t("Heavy Shock Cavalry", "重装騎兵（ヘタイロイ級）")
        case "samurai_heavy":      return t("Heavy Samurai Infantry", "重装武者隊")
        case "ashigaru_spear":     return t("Ashigaru Yari Pikemen", "長槍足軽隊")
        case "ashigaru_teppo":     return t("Ashigaru Matchlock", "鉄砲足軽隊")
        default:                   return arch.displayName
        }
    }

    func categoryShortName(_ cat: UnitCategory) -> String {
        switch cat {
        case .heavyInfantry: return t("Heavy", "重装")
        case .lightInfantry: return t("Light", "軽装")
        case .pikemen:       return t("Pike", "長槍")
        case .ranged:        return t("Ranged", "投射")
        case .lightCavalry:  return t("Lt Cav", "軽騎")
        case .heavyCavalry:  return t("Hv Cav", "重騎")
        }
    }

    func ncoRankLabel(catalog: EraRosterCatalog) -> String {
        switch catalog.id {
        case "era_roman_republic": return t("Centurions", "百人隊長")
        case "era_sengoku":        return t("Kogashira (NCOs)", "小頭")
        default:                   return t("NCOs", catalog.rankLabels.nco)
        }
    }

    func formationName(_ preset: FormationPreset) -> String {
        switch preset {
        case .line:     return t("Line", "横陣")
        case .kakuyoku: return t("Crescent", "鶴翼")
        case .gyorin:   return t("Wedge", "魚鱗")
        case .hoshi:    return t("Arrow", "鋒矢")
        case .hoen:     return t("Square", "方円")
        case .oblique:  return t("Oblique", "斜線")
        }
    }

    func formationDesc(_ preset: FormationPreset) -> String {
        switch preset {
        case .line:     return t("Balanced front across all wings.", "均等配置で正面戦線を維持")
        case .kakuyoku: return t("Hold center, advance wings to envelop flanks.", "中央を抑え、両翼を前進させて包囲を狙う")
        case .gyorin:   return t("Heavy center push with anchored flanks.", "中央を厚く前へ押し出し、両翼で支える")
        case .hoshi:    return t("Concentrated central charge for breakthrough.", "中央へ全軍で一点突破を仕掛ける")
        case .hoen:     return t("All-around defensive posture to absorb shocks.", "全周警戒で無理に動かず防御に徹する")
        case .oblique:  return t("Refused south wing, concentrated north wing.", "北翼へ戦力を斜め集中し、南翼は引き気味に保つ")
        }
    }

    func weatherName(_ kind: WeatherKind) -> String {
        switch kind {
        case .clear:     return t("Clear", "晴れ")
        case .fog:       return t("Dense Fog", "濃霧")
        case .rain:      return t("Rain", "雨")
        case .heavyRain: return t("Heavy Rain", "豪雨")
        }
    }

    func orderLabel(_ order: GroupOrder) -> String {
        switch order {
        case .advance(_, .allOutCharge, _): return t("Charge", "突撃")
        case .advance:                      return t("Advance", "前進攻勢")
        case .holdLine:                     return t("Hold Line", "守備維持")
        case .flank(.left, _):              return t("Flank Left", "左翼迂回")
        case .flank(.right, _):             return t("Flank Right", "右翼迂回")
        case .commitReserve:                return t("Commit Reserve", "予備投入")
        case .withdraw:                     return t("Withdraw", "計画後退")
        case .rally:                        return t("Rally", "再編")
        }
    }

    func routingLabel(_ state: RoutingState) -> String {
        switch state {
        case .normal: return t("Steady", "通常")
        case .shaken: return t("Shaken", "動揺")
        case .routed: return t("ROUTED", "潰走")
        }
    }

    func panelTabLabel(_ tab: CommandPanelTab) -> String {
        switch tab {
        case .orders:     return t("Orders", "命令")
        case .unitDetail: return t("Unit", "部隊詳細")
        case .logs:       return t("Dispatch", "伝令ログ")
        }
    }

    func victoryReasonLabel(_ reason: VictoryReason) -> String {
        switch reason {
        case .supremeCommanderKilled: return t("Commander Fallen", "総司令官戦死")
        case .armyCollapsed:          return t("Army Collapse", "全軍崩壊")
        case .sunsetDefenderVictory:  return t("Sunset Defense", "日没防衛")
        case .sunsetCasualtyRatio:    return t("Sunset Ratio", "日没損耗判定")
        case .draw:                   return t("Draw", "引き分け")
        }
    }

    func outcomeHeadline(_ outcome: BattleOutcome) -> String {
        let reason = victoryReasonLabel(outcome.reason)
        switch outcome.winner {
        case .player: return t("VICTORY (\(reason))", "勝利！（\(reason)）")
        case .enemy:  return t("DEFEAT (\(reason))", "敗北（\(reason)）")
        case nil:     return t("DRAW (\(reason))", "引き分け（\(reason)）")
        }
    }

    func speedScaleDescription(_ mult: Int) -> String {
        let sec = 15 * mult
        if sec < 60 {
            return t("\(mult)x (\(sec)s/s)", "\(mult)x (\(sec)秒/秒)")
        } else {
            let mins = sec / 60
            return t("\(mult)x (\(mins)m/s)", "\(mult)x (\(mins)分/秒)")
        }
    }

    // MARK: - Battle Event Log Localization (構造化イベントから多言語生成)

    func formatEvent(_ ev: BattleEventLog, units: [TacticalUnitState]) -> String {
        if !isEN { return ev.summary }

        let u1 = ev.primaryUnitID.flatMap { id in units.first(where: { $0.id == id })?.name } ?? "Unit"
        let u2 = ev.secondaryUnitID.flatMap { id in units.first(where: { $0.id == id })?.name } ?? "Enemy"

        switch ev.kind {
        case .battleStarted:
            return "Armies deployed in standoff."
        case .battleSignalSounded:
            return "Battle signal sounded! All corps launching pre-planned orders."
        case .orderDispatched:
            return "Messenger dispatched from HQ."
        case .orderExecuted:
            if let p = ev.metrics["pExec"] {
                return "Order acknowledged & executed (exec prob \(Int(p * 100))%)."
            }
            return "Order executed."
        case .orderDelayed:
            let mins = max(1, Int((ev.metrics["delayTicks"] ?? 4) * 15 / 60))
            return "Order delayed by ~\(mins) min due to confusion."
        case .orderIgnored:
            return "Corps commander hesitated and ignored the order."
        case .orderMisunderstood:
            return "Order misunderstood — corps advancing on its own initiative!"
        case .messengerIntercepted:
            return "Messenger intercepted and killed by hostile troops!"
        case .reconReported:
            return "Scout messenger returned to HQ with updated field intelligence."
        case .flankAttack:
            return "FLANK ATTACK: \(u2) struck the exposed flank of \(u1)!"
        case .rearAttack:
            return "REAR ATTACK: \(u2) hit \(u1) from behind!"
        case .officerKilled:
            let eff = Int((ev.metrics["commandEfficiency"] ?? 0.4) * 100)
            return "Officer of \(u1) killed in action! Efficiency dropped to \(eff)%."
        case .ncoKilled:
            let eff = Int((ev.metrics["commandEfficiency"] ?? 0.6) * 100)
            return "NCO of \(u1) killed (command efficiency now \(eff)%)."
        case .supremeCommanderKilled:
            return "SUPREME COMMANDER FALLEN IN HQ MELEE!"
        case .unitShaken:
            return "\(u1) is shaken under pressure."
        case .unitRouted:
            let alive = Int(ev.metrics["aliveSoldiers"] ?? 0)
            return "\(u1) ROUTED! (\(alive) men fleeing)"
        case .routingContagion:
            return "Panic spread from \(u2) — \(u1) routed in contagion!"
        case .groupBetrayal:
            return "BETRAYAL! A low-loyalty corps defected to the enemy side!"
        case .battleEnded:
            let pShare = Int((ev.metrics["playerCasualtyShare"] ?? 0.5) * 100)
            return "Battle concluded (Casualty ratio: Friendly \(pShare)% vs Enemy \(100 - pShare)%)."
        }
    }
}
