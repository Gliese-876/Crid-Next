import Foundation

// "swift tools/draw-illustrations.swift" produces Android VectorDrawable files and
// editable SVG proofs. The four drawings share one set of page coordinates.
// Android loads its compiled vectors directly, including in offline builds.
private enum Ink {
    case sky, sun, trunk, canopy, sprout, shrub, hill, face, roof, window, clock, door
    case paper, edge, spine, ribbon, cat, stripes, ear, white, nose, cover, sage, gilt
    case pages, bird, wing, belly, bib, card, envelope, slot, teal, lime, circle
    case steam, mug, tea, rim, glass, berry, twig, ink, line, highlight, shadow, far, shade

    func color(dark: Bool) -> String {
        let pair: (String, String) = switch self {
        case .sky:       ("BCD5E8", "7EA2C9")
        case .sun:       ("FDC379", "F4B973")
        case .trunk:     ("38495D", "435975")
        case .canopy:    ("82AB8B", "477F7E")
        case .sprout:    ("BBCDA6", "77A196")
        case .shrub:     ("86AB86", "477F7D")
        case .hill:      ("9FBA8C", "719D91")
        case .face:      ("FEF1E1", "9DAFC9")
        case .roof:      ("6E91B7", "51779E")
        case .window:    ("6B8DB0", "F8BE78")
        case .clock:     ("F8ECD9", "95A9C6")
        case .door:      ("6C90B6", "487099")
        case .paper:     ("FEF0DE", "99ADC6")
        case .edge:      ("EBC496", "3E506A")
        case .spine:     ("6D92B9", "4C739D")
        case .ribbon:    ("E2865A", "C87359")
        case .cat:       ("40556E", "445D7D")
        case .stripes:   ("90AECF", "89AACF")
        case .ear:       ("FAC196", "EDA57C")
        case .white:     ("FFF3E1", "DAD2CE")
        case .nose:      ("F39A71", "E18260")
        case .cover:     ("6F94BB", "577EA6")
        case .sage:      ("85AF8E", "679286")
        case .gilt:      ("F9EEDE", "DAD2D1")
        case .pages:     ("ECC591", "596B84")
        case .bird:      ("465F7C", "5B7799")
        case .wing:      ("99B5D4", "8FB1D5")
        case .belly:     ("FFF1E1", "DBD1CD")
        case .bib:       ("E98859", "E7A067")
        case .card:      ("FDF0DE", "9CAFC9")
        case .envelope:  ("7094BB", "537AA4")
        case .slot:      ("7297BF", "486F99")
        case .teal:      ("76B3AE", "498181")
        case .lime:      ("A6BF8F", "7DA18E")
        case .circle:    ("FDC378", "EFA277")
        case .steam:     ("F5E1C4", "D7CCC8")
        case .mug:       ("EFB059", "DF9B55")
        case .tea:       ("D69440", "E3A767")
        case .rim:       ("EBC18A", "C9BDB5")
        case .glass:     ("FFF2E0", "575656")
        case .berry:     ("E78F63", "D78365")
        case .twig:      ("4C5156", "698B85")
        case .ink:       ("304A67", "24374F")
        case .line:      ("FFFFFF", "91AEC9")
        case .highlight: ("FFF7E5", "FFF1E0")
        case .shadow:    ("CCA079", "34455F")
        case .far:       ("ACBE9F", "66988D")
        case .shade:     ("3B526B", "3E5675")
        }
        return "#" + (dark ? pair.1 : pair.0)
    }
}

private enum Scene: CaseIterable {
    case campus, rest, arrival, finished

    var names: (proof: String, android: String) {
        switch self {
        case .campus: ("Campus", "widget_scene_prepare")
        case .rest: ("Rest", "widget_scene_rest")
        case .arrival: ("Arrival", "scene_import")
        case .finished: ("Finished", "widget_scene_finished")
        }
    }

    var origin: (x: Int, y: Int) {
        switch self {
        case .campus: (0, 0)
        case .rest: (887, 0)
        case .arrival: (0, 443)
        case .finished: (887, 443)
        }
    }
}

private struct Curve {
    let ink: Ink
    let path: String
    var stroke: Double = 0
    let layer: String
}

private struct Picture {
    let scene: Scene
    let night: Bool
    var curves: [Curve] = []
    var layer = ""

    init(_ scene: Scene, night: Bool) {
        self.scene = scene
        self.night = night
        switch scene {
        case .campus: campus()
        case .rest: rest()
        case .arrival: arrival()
        case .finished: finished()
        }
    }

    mutating func fill(_ ink: Ink, _ path: String) {
        curves.append(Curve(ink: ink, path: path, layer: layer))
    }

    mutating func line(_ ink: Ink, _ width: Double, _ path: String) {
        curves.append(Curve(ink: ink, path: path, stroke: width, layer: layer))
    }

    mutating func dot(_ ink: Ink, _ x: Int, _ y: Int, _ r: Int) {
        fill(ink, "M\(x-r),\(y)a\(r),\(r) 0 1 0 \(r*2),0a\(r),\(r) 0 1 0 \(-r*2),0Z")
    }

    mutating func flower(_ ink: Ink, _ x: Int, _ y: Int, _ r: Int) {
        for i in 0..<5 {
            let a = Double(i) * 2 * .pi / 5
            dot(ink, x + Int((sin(a) * Double(r)).rounded()), y - Int((cos(a) * Double(r)).rounded()), r * 3 / 4)
        }
        dot(.highlight, x, y, max(2, r / 3))
    }
}

private extension Picture {
    mutating func campus() {
        // Sky, treetops and two distant swifts.
        fill(.sky, "M302,89 Q331,70 356,95 Q381,91 405,108 C349,103 355,129 302,103Z M300,148 Q322,145 332,140 Q358,118 381,132 Q395,137 405,131 Q435,121 458,141 Q431,138 409,156 C379,165 377,138 300,148Z")
        fill(.sky, "M648,88 C688,55 691,81 713,54 Q738,25 779,44 Q813,38 848,60 C729,48 769,102 684,84 Q668,83 648,88Z M542,160 Q551,154 562,154 Q571,146 582,149 Q605,123 633,143 Q650,142 665,154 C587,151 612,170 542,160Z")
        if night {
            fill(.sun, "M586,25 A39,39 0 1 0 630,79 A37,37 0 0 1 586,25Z")
        } else {
            dot(.sun, 591, 68, 41)
        }
        fill(.trunk, "M661,101 Q698,101 696,114 L704,112 L708,116 L701,118 Q709,130 676,150 Q703,116 656,135 L666,127 L651,124 Q720,122 661,101Z M716,132 Q750,132 747,144 L754,142 L759,146 L752,148 Q756,159 730,174 Q752,146 714,162 L723,154 L709,152 Q762,150 716,132Z")
        fill(.canopy, "M764,271V192 Q772,182 768,164 Q775,118 785,154 Q788,158 789,181 Q795,156 800,169 Q794,151 800,138 C801,105 815,99 821,127 Q831,158 827,182 Q832,175 831,195 C836,142 845,155 846,189 Q852,192 853,228 Q865,250 850,277Z")
        fill(.hill, "M292,235 Q296,205 315,206 Q320,192 334,195 Q336,183 347,187 Q364,153 393,181 Q415,174 427,208 L424,237Z M542,231 Q547,199 574,193 Q578,180 590,181 Q611,156 633,187 Q646,184 650,195 Q667,192 671,207 Q683,206 690,235Z")
        facade()
        grounds()
        // The cover, gutter and two curved page edges follow the same perspective.
        fill(.spine, "M27,402 Q66,361 103,351 Q285,265 474,372 Q633,259 811,357 L863,399 Q875,414 831,405 C665,375 530,378 506,407 C493,423 455,419 443,407 C407,371 232,381 51,407 Q22,412 27,402Z")
        fill(.paper, "M45,399 L101,343 C227,309 425,273 474,382 C513,277 693,303 793,340 L848,397 C689,359 541,352 499,400 Q487,411 454,404 C412,349 209,364 45,399Z")
        fill(.edge, "M103,358 C232,318 410,297 470,395 C417,315 263,313 103,358Z M54,393 C230,333 383,321 449,387 C379,329 225,341 54,393Z M478,400 C522,296 691,318 792,354 C626,313 526,326 478,400Z M501,384 C575,322 721,338 835,390 C709,348 582,329 501,384Z")
        fill(.ribbon, "M638,348 Q671,347 685,352 C696,366 692,397 696,417 L674,401 L653,419 C653,390 656,358 638,348Z")
        fill(.shadow, "M639,348 Q667,347 685,352 L689,357 Q671,354 647,353Z")
    }

    mutating func facade() {
        fill(.face, "M144,315L143,210L183,194L248,218V239H382V211H418V105H531V211H570V239H688V215L751,192L796,213V318H510L474,393L438,319Z")
        fill(.roof, "M135,222L185,188H208L258,221L222,216L183,200Z M249,225H382V247H249Z M377,216L411,184H421V216Z M531,184H539L575,216H531Z M570,225H688V248H570Z M681,221L741,188L803,218L782,218L756,201L716,216Z")
        line(.edge, 1.7, "M147,214L183,201L224,218L250,222 M251,250H381 M571,251H687 M687,222L718,217L755,202L798,219 M380,216V289 M570,215V289 M418,128V262 M531,125V262")
        fill(.roof, "M435,107 Q458,73 469,44H481 Q495,74 516,107Z M468,48V40 Q464,35 472,33 L475,11 L478,33 Q486,35 481,40V48Z M419,125V107H422V101H424L427,79L430,101H432V107H435V125Z M516,125V107H519V101H521L524,79L527,101H529V107H532V125Z")
        fill(.wing, "M470,40H481V47H470Z M435,107H516V109H435Z M420,106H435V108H420Z M517,106H531V108H517Z")
        dot(.ink,475,142,23)
        dot(.clock,475,142,19)
        line(.ink,1.8,"M475,126V142L488,133")
        line(.ink,1,"M458,142h3 M475,156v3 M489,142h3 M462,130l2,2 M462,154l2,-2 M487,154l-2,-2")
        dot(.ink,475,142,2)
        for x in [446, 468, 490] {
            fill(.ink, "M\(x),219V190a7,9 0 0 1 14,0V219Z")
            fill(.window, "M\(x+2),218V191a5.5,8 0 0 1 11,0V218Z")
            line(.ink,1.5,"M\(x-1),219h16")
        }
        for x in [396, 541] {
            fill(.ink, "M\(x),258V238a6,7 0 0 1 12,0V258Z M\(x),301V277a7,8 0 0 1 14,0V301Z")
            fill(.window, "M\(x+2),257V238a4.5,5.5 0 0 1 9,0V257Z M\(x+2),300V278a5,6 0 0 1 10,0V300Z")
        }
        for x in [166,190,226,236,695,705,738,764] {
            let top = x > 210 && x < 720 ? 226 : 218
            fill(.ink, "M\(x),\(top+24)v-20a4,4 0 0 1 8,0v20Z")
            fill(.window, "M\(x+1),\(top+24)v-18a2.7,4 0 0 1 5.4,0v18Z")
        }
        for x in [259,302,346,574,612,649] {
            let w = x < 400 ? 30 : 27
            fill(.ink, "M\(x),307V280q0,-15 15,-15q15,0 15,15V307Z")
            fill(night ? .window : .shrub, "M\(x+2),312V281q0,-14 13,-14q14,0 14,14V312Z")
            if !night { fill(.hill, "M\(x+2),312V297q13,-10 \(w-4),0V312Z") }
        }
        fill(.roof, "M435,270Q431,243 475,229Q521,241 514,270Q516,243 475,233Q437,242 435,270Z")
        fill(.edge, "M444,316V273a30,30 0 0 1 60,0V316Z")
        fill(.ink, "M452,315V273a23,23 0 0 1 46,0V315Z")
        fill(.door, "M454,315V273a21,21 0 0 1 42,0V315Z")
        line(.face,1.5,"M475,250V315")
        dot(.highlight,470,293,2)
        dot(.highlight,481,293,2)
        fill(.face, "M368,315H590L481,389L470,390Z")
        line(.clock,3,"M435,318H515 M425,324H525 M420,330H530")
    }

    mutating func grounds() {
        fill(.far, "M56,379Q36,363 62,346 Q52,333 73,317 Q68,277 111,287 Q126,261 154,264L172,302 Q206,270 233,283Q250,263 275,294Q296,286 307,300Q324,287 341,296Q359,275 378,292 Q402,277 420,308Q443,306 443,328Q468,340 470,382L199,321L104,352Z")
        fill(.shrub, "M479,378Q480,353 501,342Q502,326 519,325 Q522,307 538,309 Q551,278 570,292Q592,283 616,298Q635,285 645,308 Q684,284 706,314Q742,290 764,329 Q773,307 801,323 Q825,316 831,345 Q852,355 844,384L628,326Z")
        fill(.trunk, "M132,317 Q114,289 118,268 Q101,245 64,234 Q84,234 106,245 L102,219 L114,247 L121,256 Q121,229 132,203 Q130,173 88,147 Q116,156 134,175 L121,127 L141,171 Q151,132 193,98 Q164,141 151,168 Q151,187 145,202 Q183,175 206,121 Q205,139 193,157 Q241,133 266,103 L272,104 Q251,135 207,151 L188,168 L248,165 Q216,171 187,179 Q157,207 149,225 Q132,260 161,318Z")
        fill(.trunk, "M147,203Q179,185 206,126L209,124Q183,183 175,187Z M237,132L247,102L248,127L281,117Z")
        fill(.canopy, "M33,170C5,178 14,145 41,133Q45,119 60,112Q81,62 127,78Q133,66 146,62Q183,20 231,48C271,73 275,91 258,110Q241,115 227,106Q216,136 188,120Q160,159 123,142 Q117,161 102,155 Q95,186 63,175 Q32,197 33,170Z")
        fill(.canopy, "M34,241 Q35,229 49,224 Q50,204 74,204 Q90,183 111,194 Q141,194 125,221 Q122,235 111,225 Q94,244 77,236 Q66,261 47,249 Q33,252 34,241Z M208,173Q221,141 252,150Q279,140 287,164Q305,164 305,181Q299,197 273,184Q248,202 232,177Z")
        fill(.canopy, "M232,99 Q260,73 290,78 Q308,75 311,100 Q332,110 319,124 Q311,133 302,128 Q289,139 279,118 Q273,124 262,110Z")
        fill(.sprout, "M204,54Q211,45 232,49Q271,32 293,70 Q310,74 320,91Q331,112 303,99Q283,110 271,86Q249,91 237,72 C212,67 212,77 203,68Q197,62 204,54Z M120,112Q125,99 144,99 Q155,77 185,92 Q214,83 229,108 Q244,113 254,139 Q243,134 234,138Q220,141 213,124Q189,117 178,130 Q158,138 145,119 Q116,125 120,112Z")
        fill(.canopy, "M49,377 Q39,353 65,345Q72,319 100,327 Q112,306 135,311 Q138,265 156,260Q174,221 207,249Q225,248 232,264Q248,259 257,278Q282,274 291,312L125,353Z")
        fill(.trunk, "M738,323 Q756,297 720,277L715,266Q734,283 748,287L749,270Q752,287 758,291Q777,288 791,267 Q783,296 774,296L798,297Q768,302 756,326Z")
        fill(.canopy, "M676,279Q686,243 746,244 Q821,232 846,274Q864,293 843,298 Q841,316 813,309 Q793,307 795,292Q787,295 780,281Q756,297 739,280Q722,302 706,284Q680,292 676,279Z")
        fill(.sprout, "M673,276 Q684,250 707,248Q733,207 772,234Q788,236 795,249 Q830,238 853,266 Q867,293 839,287Q827,299 804,280 Q805,264 786,265Q777,272 769,264Q761,275 749,264Q730,285 710,276Q664,288 673,276Z")
        line(.trunk, 3, "M150,339L156,308 M196,334L189,284 M224,328L223,297")
        flower(.ribbon,155,306,11)
        flower(.ribbon,190,284,12)
        flower(.ribbon,224,297,10)
        flower(.sun,559,308,6)
        flower(.sun,580,300,7)
        flower(.sun,604,301,6)
    }
}

private extension Picture {
    mutating func rest() {
        layer = "leaves"
        // Four windblown leaves frame the two ends of the stack.
        fill(.hill, "M972,196 C991,180 982,151 1024,146 Q1044,143 1053,138 Q1024,194 972,196Z M1674,332 C1691,311 1688,297 1727,288L1744,282 Q1717,332 1674,332Z")
        fill(.shrub, "M941,209 Q950,217 969,219 C986,223 988,234 1011,238 Q954,265 941,209Z M1639,370 Q1657,347 1669,346 L1697,345 C1677,375 1658,363 1639,370Z")
        fill(.trunk, "M988,189L1030,157Q1015,172 988,189Z M1684,329L1722,300Q1706,317 1684,329Z")
        layer = "lowerBook"
        // Bottom book and gold leaf bands.
        fill(.sage, "M1007,363 C1009,332 1029,320 1050,320 L1624,320 Q1636,322 1629,334 L1584,344 L1612,392 L1626,392 Q1634,392 1634,400 Q1633,406 1623,406 C1461,408 1204,407 1034,403 Q1004,403 1007,363Z")
        fill(.paper, "M1380,342 Q1457,331 1622,335 Q1608,366 1623,392 L1383,399 C1370,397 1366,359 1380,342Z")
        fill(.pages, "M1380,342Q1440,333 1622,335L1620,340Q1520,337 1380,342Z")
        line(.pages,1.4,"M1404,355L1618,350 M1408,368L1615,363 M1390,383L1617,376")
        fill(.gilt, "M1061,324H1077Q1050,366 1068,404H1055Q1040,364 1061,324Z M1090,324H1103Q1078,360 1095,404H1081Q1065,367 1090,324Z M1347,326H1362Q1332,374 1356,406H1340Q1320,374 1347,326Z")
        layer = "body"
        // The cat behind the upper book, before the nearer forepaws and tail.
        fill(.cat, "M1051,244 C1065,182 1117,91 1197,73 C1257,54 1322,68 1377,89 L1522,113 Q1572,141 1569,210 C1599,214 1608,242 1597,253 H1171L1134,288 Q1087,264 1051,244Z")
        fill(.stripes, "M1183,78 C1219,81 1239,116 1243,151 Q1211,84 1140,101 Q1158,86 1183,78Z M1228,68 Q1269,64 1271,65 Q1295,98 1260,158Q1266,93 1228,68Z M1316,70 Q1336,73 1350,79 Q1348,102 1290,152Q1319,87 1316,70Z")
        fill(.stripes, "M1075,180 C1110,119 1201,99 1234,174 Q1159,124 1112,215 Q1117,173 1160,145 Q1123,147 1075,180Z M1139,227 C1167,179 1223,164 1239,206Q1241,213 1238,221Q1199,184 1139,227Z")
        fill(.stripes, "M1277,178 Q1306,136 1338,175 Q1318,157 1277,178Z M1278,233 Q1257,195 1314,181 Q1337,177 1356,198 Q1300,163 1278,233Z M1305,244 C1293,215 1341,180 1374,205 Q1339,194 1318,247Z M1338,249Q1351,206 1393,211Q1360,223 1350,251Z")
        fill(.shade, "M1454,201 Q1487,182 1558,215Q1600,212 1601,247H1481Z")
        fill(.trunk, "M1541,217 C1580,203 1607,223 1603,248H1523Z")
        layer = "upperBook"
        // Upper volume, open edge and ribbon.
        fill(.cover, "M1157,234Q1346,233 1640,244Q1650,246 1648,256Q1647,262 1635,262L1576,271V315L1642,315Q1652,316 1647,324 Q1644,328 1635,327H1205C1163,327 1124,315 1133,266Q1137,236 1157,234Z")
        fill(.paper, "M1464,261 Q1538,265 1639,261 Q1628,288 1639,315Q1543,315 1465,318 C1447,318 1448,274 1464,261Z")
        fill(.pages, "M1464,261L1639,261L1636,266L1459,267Z M1473,280L1635,276L1635,278Z M1464,292L1634,289L1634,291Z M1463,304L1635,301L1636,303Z")
        fill(.gilt, "M1217,235H1231 C1213,260 1206,297 1220,321H1206Q1185,280 1217,235Z M1246,235H1260Q1229,282 1247,322H1234C1219,295 1229,253 1246,235Z")
        fill(.ribbon, "M1545,278L1588,278C1596,304 1594,348 1593,378L1570,357L1546,380Q1552,294 1545,278Z")
        fill(.bib, "M1546,279H1588L1590,284L1547,282Z")
        layer = "tail"
        // The near tail curls around both book spines. Each band follows its curve.
        fill(.cat, "M1053,235 C1018,358 1216,432 1291,404C1331,390 1316,347 1276,341 C1224,332 1164,321 1137,288 Q1115,259 1130,227Z")
        fill(.stripes, "M1049,255Q1057,211 1080,212 Q1102,214 1105,246 Q1078,222 1049,255Z M1053,286 Q1076,228 1134,287 Q1092,263 1065,309Z M1086,338 Q1094,302 1137,297L1167,310 Q1121,316 1116,365Z M1154,385Q1144,338 1193,320L1218,328Q1168,352 1184,400Z M1225,406Q1206,353 1254,337L1279,342Q1233,368 1256,409Z")
        catFace()
    }

    mutating func catFace() {
        layer = "head"
        // Face and ears share one silhouette. White strokes are whiskers and eyelids.
        fill(.cat, "M1369,126Q1387,28 1399,27Q1409,20 1460,92Q1493,96 1525,118 Q1605,87 1609,103Q1611,119 1567,187 Q1582,255 1492,247Q1394,253 1357,206 Q1325,165 1369,126Z")
        fill(.ear, "M1369,126Q1376,59 1395,34 Q1408,14 1435,105Q1404,96 1369,126Z M1536,143Q1604,91 1609,106 Q1611,123 1567,188Q1559,159 1536,143Z")
        fill(.white, "M1369,126Q1383,104 1406,96L1393,94Q1406,90 1418,96L1398,88Q1411,86 1424,91L1410,76L1427,85L1417,57Q1428,75 1435,105L1422,97L1427,104L1412,101L1419,105Q1396,103 1369,126Z")
        fill(.white, "M1536,143L1589,110L1557,135L1570,131L1551,143L1562,144L1551,147L1564,157L1558,156Q1568,171 1567,188Q1558,156 1536,143Z")
        fill(.stripes, "M1460,92L1473,94L1448,151Z M1488,98L1499,102Q1495,122 1470,165Z M1513,109L1523,115L1489,168Z")
        fill(.white, "M1370,207 Q1389,199 1400,198 L1386,188 L1407,193 Q1429,185 1435,187L1472,152Q1470,186 1477,198 Q1492,213 1528,219L1511,220L1531,227L1508,223L1520,231L1503,229L1517,240L1492,237L1501,243 Q1404,263 1370,207Z")
        fill(.white, "M1381,144 C1391,158 1433,141 1437,187 L1431,191Q1434,161 1405,155Q1384,154 1381,144Z M1473,201 Q1492,175 1519,190 Q1536,202 1548,198Q1539,206 1521,196 Q1493,181 1478,204Z")
        fill(.stripes, "M1336,147Q1356,141 1373,149Z")
        fill(.white, "M1306,165Q1364,155 1412,190L1402,193 Q1370,165 1306,165Z M1305,187Q1350,168 1402,195L1393,196Q1351,178 1305,187Z M1321,207Q1357,188 1399,202L1393,206Q1353,196 1321,207Z M1528,228Q1541,235 1559,239Q1541,239 1520,230Z")
        fill(.nose, "M1435,200Q1439,195 1459,205Q1465,211 1450,214L1443,219 Q1435,209 1435,200Z")
        fill(.ink, "M1438,206Q1435,202 1441,204L1444,211Q1438,212 1438,206Z M1451,211Q1458,207 1457,211Q1456,214 1451,214Z M1414,218 Q1432,232 1442,215Q1447,237 1469,235 Q1454,244 1441,224 Q1421,233 1414,218Z")
        layer = "paws"
        fill(.white, "M1359,258Q1378,224 1406,233Q1428,244 1435,278Q1442,326 1400,320Q1373,319 1373,293Q1374,272 1359,258Z")
        fill(.ink, "M1386,316Q1401,308 1399,287Q1407,304 1391,318Z M1411,320Q1423,308 1418,287 Q1428,304 1416,320Z")
        fill(.white, "M1513,245 Q1516,216 1557,217 C1581,217 1592,235 1586,245 Q1577,264 1536,259Q1516,258 1513,245Z")
        fill(.ink, "M1533,258Q1523,249 1542,231Q1529,248 1536,259Z M1558,259Q1547,250 1565,236Q1552,250 1562,259Z")
    }
}

private extension Picture {
    mutating func arrival() {
        // The sheet enters behind the two side flaps. The ticket remains editable
        // independently of the crease, the four printed slots and the seal.
        fill(.envelope, "M467,723 L610,617 L705,616 Q725,606 739,614 L834,686 L817,867 L443,865Z")
        fill(.card, "M455,608 Q510,597 655,551 L746,730 L642,812 L540,798Z")
        if !night {
            line(.edge, 3, "M525,757L455,608Q513,596 655,552L746,731")
        }
        fill(.slot, "M513,633L575,628L557,656L497,662Z M635,689L701,685L683,714L616,719Z")
        fill(.teal, "M576,660L638,655L620,684L558,689Z")
        fill(.lime, "M566,732L629,728L611,757L548,761Z")
        dot(.circle,635,607,24)
        fill(.envelope, "M467,723L568,786Q615,767 662,781 L834,686 L817,867L443,865Z")
        line(.line, 4, "M444,865 L561,791 Q611,761 663,781 L816,868 M467,723L568,786 M662,781L834,686")
        // Lower wing fans behind the forked tail.
        fill(.shade, "M318,647 Q389,617 390,654 C384,700 297,757 242,787 C205,810 150,835 123,842 Q119,837 156,817 Q146,813 180,793 Q175,784 202,771 Q203,756 225,747 Q222,734 246,721 Q241,711 266,695 Q260,689 276,674Z")
        fill(.bird, "M280,677 Q302,684 321,673 L310,695 L274,715 L239,733L231,732L259,718Q240,716 268,698Z M202,766 Q198,760 222,748L274,727Z")
        fill(.wing, "M319,662 C309,670 309,681 317,685Q295,699 310,705Q283,726 296,731 Q271,754 272,774 Q324,741 346,720 Q346,707 353,701 Q351,691 365,675 Q353,668 357,651Z")
        fill(.stripes, "M267,695 Q302,689 311,683Q292,694 263,698Z M245,720Q275,712 305,701Q269,722 243,724Z M224,745Q254,738 288,719Q261,740 222,749Z M202,769Q241,761 279,737Q238,767 201,773Z M176,793Q204,786 267,757Q212,790 173,797Z M151,817Q209,796 255,775Q197,808 151,820Z")
        // Upper wing, with feather tips cut directly into the silhouette.
        fill(.cat, "M312,630 Q279,618 273,603 Q270,593 276,590 Q258,575 265,568 Q239,554 247,547 Q213,534 220,526 Q188,511 195,505 Q169,495 171,487 Q148,479 149,473 Q121,456 133,457 C213,464 351,503 372,550 C380,567 368,573 374,595 L354,632Z")
        fill(.shade, "M171,489 Q199,475 263,507Q201,502 195,505Z M212,519Q242,500 300,531Q231,518 219,526Z M248,559Q270,548 312,556Q278,560 265,568Z")
        fill(.wing, "M299,502 Q326,509 350,526 Q335,545 352,562 Q336,585 356,598 L321,636 L293,639 Q280,610 319,585 Q296,571 315,556 Q293,546 312,540 Q287,527 308,523 Q282,505 299,502Z")
        fill(.stripes, "M149,472 Q202,473 273,500 Q211,481 149,475 Z M175,491 Q239,495 289,518 Q220,498 175,494Z M194,506 Q228,493 293,519 Q235,501 194,509Z M218,526 Q250,513 297,534 Q240,517 218,529Z M245,548Q268,538 306,552 Q263,542 245,551Z M263,569 Q279,557 308,565Q284,562 263,572Z M272,590 Q291,576 316,581Q291,581 273,592Z")
        // Back, head and forked tail. The very tip of the bill touches the sheet.
        fill(.cat, "M39,587 C100,586 185,619 239,621 Q259,622 284,609Q293,607 306,625 Q319,595 365,594 Q395,569 423,577 Q439,579 446,596L460,605Q433,609 403,637 Q349,673 262,667 C199,665 106,714 37,728 C52,719 152,690 176,665 Q176,659 186,649 Q173,641 175,637 L157,625Q119,605 39,587Z")
        fill(.bird, "M39,587Q99,596 157,621 Q227,637 271,633 Q207,628 192,616Q235,627 261,619Q275,617 289,608 L303,633Q369,613 402,636Q297,664 244,667Q135,699 37,728 Q149,685 190,655Q173,615 39,587Z")
        fill(.stripes, "M155,625Q177,616 220,630Q177,621 157,627Z M174,638Q188,630 225,636Q193,634 176,641Z M183,650Q200,643 226,643Q205,646 182,653Z M174,666Q195,663 227,651Q201,666 173,668Z M150,681Q170,680 222,658Q166,685 148,684Z")
        fill(.wing, "M287,609Q297,591 316,585Q341,581 352,595Q318,606 310,634L291,636 Q284,631 287,609Z")
        fill(.belly, "M209,669 C261,651 332,604 399,631 L423,625 Q378,672 308,671Q244,668 209,669Z")
        fill(.bib, "M397,631 Q398,603 426,604Q438,604 442,613 L409,636Z M428,596Q446,586 446,600L438,604Z")
        dot(.white,421,598,7)
        dot(.ink,421,598,5)
        fill(.trunk, "M437,605 Q443,596 448,597 Q466,598 476,613Q458,601 440,613Z")
        line(.white,1.2,"M442,607 Q461,603 475,615")
    }
}

private extension Picture {
    mutating func finished() {
        // Low sun, clouds and a fruiting branch behind the stack of books.
        dot(.sun,1127,582,65)
        fill(.sky, "M935,597Q951,579 966,584Q978,575 991,580 Q1018,552 1050,580 Q1071,575 1083,586Q1098,582 1106,590 Q1119,589 1126,597Z M1111,622 Q1128,610 1143,613Q1166,596 1183,605Q1202,589 1222,607 Q1238,605 1253,620Z M996,642Q1010,629 1024,632 Q1034,623 1048,627 Q1066,614 1093,629 Q1107,627 1115,632 Q1134,630 1145,642Z")
        line(.twig,4.4,"M1550,785Q1581,751 1586,728Q1615,665 1669,642 M1586,725Q1588,703 1574,676 M1611,685Q1625,654 1622,632 M1617,679Q1641,664 1679,666 M1598,703Q1635,682 1655,683 M1575,751Q1596,740 1615,736 M1584,832 Q1615,784 1681,750 M1623,791 Q1649,779 1666,794")
        line(.twig,1.8,"M1647,684l14,10 M1631,687l16,10 M1620,693l12,11 M1647,768l10,-21 M1661,763l27,0 M1665,760l6,10")
        fill(.hill, "M1619,661 Q1589,622 1637,582 Q1657,629 1619,661Z M1655,652 Q1660,614 1727,591 Q1711,650 1655,652Z M1585,708C1557,687 1548,669 1557,633 Q1607,662 1585,708Z M1656,668 C1704,650 1726,665 1742,703 C1716,688 1698,713 1656,668Z M1595,741Q1624,702 1678,722Q1632,767 1595,741Z M1622,788Q1684,761 1693,817Q1662,813 1652,800Q1637,788 1622,788Z")
        fill(.twig, "M1654,652L1683,627L1657,653Z M1617,659L1620,634L1621,660Z M1586,708L1579,681L1588,701Z M1654,669Q1686,669 1702,679Q1687,671 1654,667Z M1594,741L1622,733L1595,743Z")
        for (x,y) in [(1654,681),(1663,693),(1649,696),(1634,705),(1657,746),(1681,748),(1688,762),(1672,770)] {
            dot(.berry,x,y,7)
        }
        stackedVolumes()
        teacup()
    }

    mutating func stackedVolumes() {
        fill(.sage, "M1018,779L1270,740L1596,775Q1611,777 1599,787L1564,797L1570,833L1598,836 Q1611,837 1601,847L1397,875Q1391,876 1377,875L1019,854 C986,852 991,790 1018,779Z")
        fill(.paper, "M1381,814 Q1525,793 1595,786 Q1581,814 1596,836 L1393,866 Q1374,867 1372,851 Q1368,825 1381,814Z")
        fill(.pages, "M1380,814 Q1507,793 1595,786 L1593,792 Q1536,795 1381,816Z M1392,829L1589,799L1589,802Z M1402,840L1588,812L1588,815Z M1395,855L1590,824L1591,827Z")
        line(.gilt, 2.3, "M1034,780L1381,802L1579,777")
        fill(.gilt, "M1063,783L1076,784 Q1056,817 1067,857L1054,856Q1036,822 1063,783Z M1090,785L1103,786Q1082,821 1097,859L1081,858Q1065,825 1090,785Z")
        fill(.cover, "M1083,706 L1266,678Q1346,667 1558,697Q1575,700 1563,710L1538,721L1544,758 L1562,763Q1576,768 1562,774 L1381,798 Q1363,798 1346,795L1081,779C1047,776 1053,716 1083,706Z")
        fill(.paper, "M1379,737Q1501,721 1557,711 Q1544,743 1562,763L1382,788 C1365,788 1366,748 1379,737Z")
        fill(.edge, "M1380,737Q1500,721 1557,711L1554,716Q1474,725 1380,739Z M1393,749L1552,724L1552,726Z M1393,762L1552,736L1553,739Z M1402,774L1554,751L1556,754Z")
        fill(.gilt, "M1103,708L1115,709Q1092,740 1109,780L1096,779Q1081,742 1103,708Z M1125,710L1137,711Q1113,741 1130,781L1117,780Q1102,746 1125,710Z")
        line(.paper, 2, "M1086,707L1381,725L1553,700")
        fill(.ribbon, "M1313,732L1352,735Q1338,768 1333,840L1312,817L1288,837Q1301,746 1313,732Z")
        fill(.roof, "M1223,690C1260,668 1415,671 1420,703 Q1418,719 1348,720Q1257,715 1223,690Z")
    }

    mutating func teacup() {
        fill(.mug, "M1436,599 C1496,550 1552,647 1430,684L1425,670 C1517,635 1493,578 1441,611Z")
        fill(.rim, "M1242,577 C1249,557 1419,555 1436,576 C1481,688 1397,722 1333,718 C1246,715 1204,670 1242,577Z")
        fill(.glass, "M1247,583 C1286,599 1401,600 1431,584 C1468,685 1394,714 1334,713 C1262,711 1211,677 1247,583Z")
        fill(.mug, "M1235,620 C1263,605 1412,606 1437,618 C1452,694 1386,711 1332,709 C1256,704 1223,683 1235,620Z")
        fill(.tea, "M1236,619 C1255,600 1424,600 1437,618 C1448,638 1240,636 1236,619Z")
        fill(.glass, "M1249,579 C1268,563 1412,561 1430,579 C1446,594 1260,600 1249,579Z")
        fill(.highlight, "M1249,595 Q1230,639 1257,667Q1245,643 1256,599Z M1293,689 Q1331,695 1379,655Q1341,697 1293,695Z")
        line(.highlight, 2, "M1329,684Q1342,678 1341,666 M1335,682Q1359,676 1376,685")
        fill(.highlight, "M1342,676Q1320,673 1335,658Q1340,655 1344,660Q1357,659 1348,672Z M1365,686Q1373,672 1390,685Q1376,696 1365,686Z")
        for (x,y) in [(1397,633),(1380,645),(1412,644),(1389,662),(1406,662)] { dot(.highlight,x,y,11) }
        dot(.highlight,1397,649,12)
        dot(.tea,1397,649,3)
        for (x,y) in [(1397,642),(1390,645),(1390,652),(1397,656),(1403,653),(1404,647)] { dot(.tea,x,y,1) }
        fill(.steam, "M1335,583 C1377,547 1312,548 1301,522C1284,481 1381,484 1410,466 C1403,491 1285,491 1350,542 Q1369,564 1335,583Z M1344,582 C1407,540 1320,548 1365,514 C1385,498 1470,492 1439,456 C1471,464 1468,489 1433,501 C1376,517 1364,523 1376,544 Q1389,567 1344,582Z")
    }
}

private extension Picture {
    func svg() -> String {
        let paths = curves.map { curve in
            let color = curve.ink.color(dark: night)
            let style = curve.stroke == 0 ? "fill=\"\(color)\"" :
                "fill=\"none\" stroke=\"\(color)\" stroke-width=\"\(curve.stroke)\" stroke-linecap=\"round\" stroke-linejoin=\"round\""
            return "        <path \(style) d=\"\(curve.path)\"/>"
        }
        return """
        <svg xmlns="http://www.w3.org/2000/svg" width="360" height="180" viewBox="0 0 888 444">
        <rect width="888" height="444" fill="\(night ? "#141820" : "#FFFFFF")"/>
        <g transform="translate(-\(scene.origin.x),-\(scene.origin.y))">
        \(paths.joined(separator: "\n"))
        </g>
        </svg>

        """
    }

    func android() -> String {
        var paths: [String] = []
        var open = ""
        for curve in curves {
            if open != curve.layer {
                if !open.isEmpty { paths.append("        </group>") }
                open = curve.layer
                let pivot: (x: Int, y: Int) = switch open {
                case "body": (1280, 235)
                case "tail": (1062, 234)
                case "head": (1464, 230)
                default: (1331, 222)
                }
                paths.append("        <group android:name=\"\(open)\" android:pivotX=\"\(pivot.x)\" android:pivotY=\"\(pivot.y)\">")
            }
            let color = curve.ink.color(dark: night)
            let style = curve.stroke == 0 ? "android:fillColor=\"\(color)\"" :
                "android:strokeColor=\"\(color)\" android:strokeWidth=\"\(curve.stroke)\" android:strokeLineCap=\"round\" android:strokeLineJoin=\"round\""
            let indent = open.isEmpty ? "        " : "            "
            paths.append("\(indent)<path \(style) android:pathData=\"\(curve.path)\"/>")
        }
        if !open.isEmpty { paths.append("        </group>") }
        return """
        <vector xmlns:android="http://schemas.android.com/apk/res/android"
            android:width="180dp" android:height="90dp"
            android:viewportWidth="888" android:viewportHeight="444">
            <group android:translateX="-\(scene.origin.x)" android:translateY="-\(scene.origin.y)">
        \(paths.joined(separator: "\n"))
            </group>
        </vector>

        """
    }
}

private let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
private let proofs = root.appending(path: "docs/assets/illustrations")
private let android = root.appending(path: "app/src/main/res/drawable")
try FileManager.default.createDirectory(at: proofs, withIntermediateDirectories: true)

for scene in Scene.allCases {
    for dark in [false, true] {
        let art = Picture(scene, night: dark)
        let flavor = dark ? "dark" : "light"
        let file = android.appending(path: "\(scene.names.android)_\(flavor).xml")
        try art.android().write(to: file, atomically: true, encoding: .utf8)
        let vector = proofs.appending(path: "\(scene.names.proof.lowercased())-\(flavor).svg")
        try art.svg().write(to: vector, atomically: true, encoding: .utf8)
    }
}
