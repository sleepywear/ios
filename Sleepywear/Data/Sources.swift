import Foundation

/// The published studies behind each figure the app works out, linked by DOI.
enum Source: String, CaseIterable, Identifiable, Sendable {
    // Heart rate and HRV
    case kinnunen2020, cao2022, miller2022, dial2025
    // Breathing
    case charlton2016, natarajan2021, miller2020, schafer2008
    // Blood oxygen
    case nitzan2014, louie2018, sjoding2020, baumert2020
    // Skin temperature
    case krauchi1999, maijala2019, smarr2020
    // Sleep
    case svensson2024, robbins2024, watson2015, smith2018, ohayon2017
    // Your usual
    case plews2013, buchheit2014
    // Activity
    case tudorLocke2020, piercy2018, byrne2005, frankenfield2005, schantz2022, kristiansson2023
    // Sleep stage models
    case walch2019
    // Pulse waveform
    case wolling2021, goda2024, jerve2024, elgendi2016

    var id: String { rawValue }

    var citation: String {
        switch self {
        case .kinnunen2020: "Kinnunen H, Rantanen A, Kenttä T, Koskimäki H. Physiol Meas 2020;41(4):04NT01."
        case .cao2022: "Cao R, Azimi I, Sarhaddi F, et al. J Med Internet Res 2022;24(1):e27487."
        case .miller2022: "Miller DJ, Sargent C, Roach GD. Sensors 2022;22(16):6317."
        case .dial2025: "Dial MB, Hollander ME, Vatne EA, et al. Physiol Rep 2025;13(16):e70527."
        case .charlton2016: "Charlton PH et al. Physiol Meas 2016;37(4):610."
        case .natarajan2021: "Natarajan A et al. NPJ Digit Med 2021;4:136."
        case .miller2020: "Miller DJ et al. PLoS One 2020;15:e0243693."
        case .schafer2008: "Schäfer A, Kratky KW. Ann Biomed Eng 2008;36(3):476–485."
        case .nitzan2014: "Nitzan M, Romem A, Koppel R. Med Devices (Auckl) 2014;7:231–239."
        case .louie2018: "Louie A, Feiner JR, Bickler PE, et al. Anesthesiology 2018;128:520–530."
        case .sjoding2020: "Sjoding MW et al. N Engl J Med 2020;383:2477–2478."
        case .baumert2020: "Baumert M et al. Eur Heart J 2020;41:533–541."
        case .krauchi1999: "Kräuchi K et al. Nature 1999;401:36–37."
        case .maijala2019: "Maijala A et al. BMC Womens Health 2019;19:150."
        case .smarr2020: "Smarr BL et al. Sci Rep 2020;10:21640."
        case .svensson2024: "Svensson T et al. Sleep Med 2024;115:251–263."
        case .robbins2024: "Robbins R et al. Sensors 2024;24(20):6532."
        case .watson2015: "Watson NF et al. J Clin Sleep Med 2015;11(6):591–592."
        case .smith2018: "Smith MT et al. J Clin Sleep Med 2018;14(7):1231–1237."
        case .ohayon2017: "Ohayon M, Wickwire EM, Hirshkowitz M, et al. Sleep Health 2017;3(1):6–19."
        case .plews2013: "Plews DJ, Laursen PB, Stanley J, Kilding AE, Buchheit M. Sports Med 2013;43(9):773–781."
        case .buchheit2014: "Buchheit M. Front Physiol 2014;5:73."
        case .tudorLocke2020: "Tudor-Locke C et al. Int J Behav Nutr Phys Act 2020;17:137."
        case .piercy2018: "Piercy KL et al. JAMA 2018;320(19):2020–2028."
        case .byrne2005: "Byrne NM et al. J Appl Physiol 2005;99(3):1112–1119."
        case .frankenfield2005: "Frankenfield D et al. J Am Diet Assoc 2005;105(5):775–789."
        case .schantz2022: "Schantz P et al. Front Public Health 2022;10:911863."
        case .kristiansson2023: "Kristiansson E et al. BMC Med Res Methodol 2023;23:50."
        case .walch2019: "Walch O. Motion and heart rate from a wrist-worn wearable and labeled sleep from polysomnography. PhysioNet 2019."
        case .wolling2021: "Wolling F, Wasala SM, Van Laerhoven K. IEEE EMBC 2021:1157–1163."
        case .goda2024: "Goda MÁ, Charlton PH, Behar JA. Physiol Meas 2024;45(4):045001."
        case .jerve2024: "Jerve FW, Hjelme DR, Kalvøy H, Allen J, Tronstad C. Sensors 2024;24(20):6505."
        case .elgendi2016: "Elgendi M. Bioengineering 2016;3(4):21."
        }
    }

    var doi: String {
        switch self {
        case .kinnunen2020: "10.1088/1361-6579/ab840a"
        case .cao2022: "10.2196/27487"
        case .miller2022: "10.3390/s22166317"
        case .dial2025: "10.14814/phy2.70527"
        case .charlton2016: "10.1088/0967-3334/37/4/610"
        case .natarajan2021: "10.1038/s41746-021-00493-6"
        case .miller2020: "10.1371/journal.pone.0243693"
        case .schafer2008: "10.1007/s10439-007-9428-1"
        case .nitzan2014: "10.2147/MDER.S47319"
        case .louie2018: "10.1097/ALN.0000000000002002"
        case .sjoding2020: "10.1056/NEJMc2029240"
        case .baumert2020: "10.1093/eurheartj/ehy838"
        case .krauchi1999: "10.1038/43366"
        case .maijala2019: "10.1186/s12905-019-0844-9"
        case .smarr2020: "10.1038/s41598-020-78355-6"
        case .svensson2024: "10.1016/j.sleep.2024.01.020"
        case .robbins2024: "10.3390/s24206532"
        case .watson2015: "10.5664/jcsm.4758"
        case .smith2018: "10.5664/jcsm.7230"
        case .ohayon2017: "10.1016/j.sleh.2016.11.006"
        case .plews2013: "10.1007/s40279-013-0071-8"
        case .buchheit2014: "10.3389/fphys.2014.00073"
        case .tudorLocke2020: "10.1186/s12966-020-01045-z"
        case .piercy2018: "10.1001/jama.2018.14854"
        case .byrne2005: "10.1152/japplphysiol.00023.2004"
        case .frankenfield2005: "10.1016/j.jada.2005.02.005"
        case .schantz2022: "10.3389/fpubh.2022.911863"
        case .kristiansson2023: "10.1186/s12874-023-01868-x"
        case .walch2019: "10.13026/hmhs-py35"
        case .wolling2021: "10.1109/EMBC46164.2021.9630955"
        case .goda2024: "10.1088/1361-6579/ad33a2"
        case .jerve2024: "10.3390/s24206505"
        case .elgendi2016: "10.3390/bioengineering3040021"
        }
    }

    var url: URL { URL(string: "https://doi.org/\(doi)")! }
}
