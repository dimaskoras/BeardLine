import Foundation

struct Look: Identifiable, Codable, Equatable {
    let id: String
    let category: String
    var mask: Mask
    var hair = HairSettings()

    static let catalog: [Look] = {
        var result = [Look]()
        func add(_ id: String, _ name: String, _ zones: [Zone], _ category: String = "Борода") {
            result.append(Look(id:id,category:category,mask:Mask(name:name,zones:zones)))
        }
        // Coordinates in hundredths of the eye-to-chin scale.
        func zone(_ kind: Kind, _ mm: Double, _ points: [(Int,Int)]) -> Zone {
            Zone(type:kind,mm:mm,points:points.map { [Double($0.0)/100,Double($0.1)/100] })
        }
        func lip(_ width: Int = 24, _ end: Int = 59, _ mm: Double = 5, _ top: Int = 48) -> Zone {
            zone(.mustache,mm,[(0,top+1),(6,top),(width-6,min(52,top+3)),(width,min(end-4,top+7)),
                (width+2,end),(width-3,end-2),(12,55),(0,54)])
        }
        func jaw(_ w: Int, _ y: Int, _ bottom: Int, _ mm: Double, _ corner: Int = 92) -> Zone {
            zone(.beard,mm,[(0,y),(11,y-1),(22,y-5),(w-8,y-18),(w,y-35),
                (w+3,y-19),(w-5,76),(32,corner),(15,bottom-2),(0,bottom)])
        }
        func chin(_ w: Int, _ start: Int, _ bottom: Int, _ mm: Double, _ taper: Int = 0) -> Zone {
            zone(.chin,mm,[(0,start),(w/2,start-1),(w,start-4),(w+1,start+4),
                (w-taper,bottom-5),(w/2,bottom-2),(w/3,bottom),(0,bottom)])
        }
        func side(_ w: Int, _ end: Int, _ spread: Int, _ mm: Double) -> Zone {
            zone(.sideburn,mm,[(w,15),(79,13),(81,25),(78,end-6),(72,end),
                (w-spread,end-2),(w-spread/2,end-10),(w+1,26)])
        }
        let short = Mask.basic.zones[0]
        let round = zone(.beard,14,[(0,74),(14,72),(25,56),(47,47),(71,24),(76,39),
            (67,69),(46,90),(24,101),(0,106)])
        let box = zone(.beard,18,[(0,74),(16,72),(26,55),(55,40),(72,20),(77,33),
            (68,72),(38,100),(31,105),(0,105)])
        let point = zone(.beard,52,[(0,74),(14,73),(25,56),(48,49),(73,24),
            (78,39),(66,66),(41,86),(20,98),(0,115)])
        let link = zone(.chin,7,[(14,74),(20,67),(21,55),(25,55),(28,62),(26,74),(21,81),(15,82)])
        let tuft = chin(8,74,85,5)
        add("short","Короткая",[short])
        add("round","Округлая",[round,lip()])
        add("box","Квадратная",[box,lip(26,62)])
        add("duck","Утиный хвост",[point,lip(26,60,8)])
        add("full","Полная",[Mask.styles[2].zones[0],lip(27,63,9),side(68,45,3,7)])
        add("garibaldi","Гарибальди",[jaw(75,76,114,65,101),lip(29,63,10)])
        add("bandholz","Бандхольц",[jaw(76,73,120,88,102),lip(31,65,14),side(66,51,4,10)])
        add("spade","Лопата",[jaw(68,75,108,46,105),lip(27,60)])
        add("strap","Ремешок",[jaw(75,93,104,4,94)])
        add("curtain","Шкиперская",[jaw(73,83,109,17,96)])
        add("dutch","Голландская",[jaw(76,78,115,40,104),side(67,50,5,8)])
        add("verdi","Верди",[jaw(63,80,106,22),lip(32,57,9)])
        add("goatee","Эспаньолка",[chin(23,74,104,12),link,lip()])
        add("van-dyke","Ван Дейк",[chin(16,74,108,29,8),lip(27,56,7)])
        add("balbo","Бальбо",[jaw(47,86,105,13),tuft,lip(24,58)])
        add("anchor","Якорь",[zone(.chin,8,[(0,74),(6,74),(8,86),(24,84),(36,74),
            (30,88),(16,98),(0,104)]),lip(21,57,4)])
        add("petite","Козлиная",[chin(13,78,106,24,6)])
        add("island","Островок",[tuft])
        add("circle","Кольцевая",[chin(26,80,96,7),link,lip(25,62)])
        add("royal","Королевская",[chin(10,74,91,9),lip(28,58)])
        add("day","Однодневная",[jaw(71,79,103,0.6),lip(23,58,0.6)],"Щетина")
        add("three","Трёхдневная",[Zone(type:.beard,mm:1.5,points:short.points),lip(25,60,1.5)],"Щетина")
        add("week","Недельная",[jaw(75,75,110,3),lip(27,63,3),side(68,40,2,3)],"Щетина")
        add("low","Низкая щетина",[jaw(69,87,106,2)],"Щетина")
        add("pencil","Карандаш",[lip(22,57,2,51)],"Усы")
        add("chevron","Шеврон",[lip(26,61,6,46)],"Усы")
        add("walrus","Морж",[lip(30,67,13,45)],"Усы")
        add("english","Английские",[lip(34,56,8,50)],"Усы")
        add("brush","Щётка",[zone(.mustache,4,[(0,48),(4,47),(9,48),(10,51),(10,55),(7,55),(4,54),(0,54)])],"Усы")
        add("handlebar","Закрученные",[zone(.mustache,10,[(0,49),(9,47),(23,52),(30,51),
            (35,46),(34,53),(29,58),(23,59),(11,55),(0,54)])],"Усы")
        add("horseshoe","Подкова",[lip(25,62),zone(.mustache,5,[(21,56),(26,55),(29,62),
            (29,80),(26,85),(22,83),(23,70),(22,64)])],"Усы")
        add("dali","Дали",[zone(.mustache,5,[(0,51),(9,50),(20,52),(29,48),(36,40),
            (34,48),(26,54),(20,56),(10,54),(0,54)])],"Усы")
        add("temple","Короткие виски",[side(67,39,1,4)],"Бакенбарды")
        add("straight","Прямые",[side(64,57,0,6)],"Бакенбарды")
        add("chops","Пышные",[side(62,74,30,19)],"Бакенбарды")
        add("friendly","С усами",[side(63,66,40,11),lip(29,62,7)],"Бакенбарды")
        return result
    }()
}

struct HairSettings: Codable, Equatable {
    var source: ColorSource?
    var red = 0.24, green = 0.15, blue = 0.10
    var gray = 0.08, density = 0.82
    var zoneDensity = [Int:Double]()
}

struct Fitting: Codable, Equatable {
    var selected = Look.catalog[0]
    var shavingMask: Mask { selected.mask }
    var favorites = [Look]()
    var comparison = [Look.catalog[0],Look.catalog[1]]
    mutating func pin(_ item: Look? = nil) {
        let pinned = item ?? selected
        comparison.removeAll { $0.id == pinned.id }
        comparison.insert(pinned,at:0)
        comparison = Array(comparison.prefix(4))
    }
    mutating func step(_ delta: Int) {
        let all = Look.catalog
        let current = all.firstIndex { $0.id == selected.id } ?? (delta > 0 ? -1 : 0)
        let next = all[(current+all.count+delta)%all.count]
        selected = favorites.first { $0.id == next.id } ?? next
    }
    func validate() throws {
        guard (2...4).contains(comparison.count) else { throw Problem("Проверьте набор сравнения") }
        for item in favorites + comparison + [selected] {
            try item.mask.validate()
            let h = item.hair
            guard ([h.red,h.green,h.blue,h.gray,h.density]+Array(h.zoneDensity.values)).allSatisfy({ (0...1).contains($0) })
            else { throw Problem("Проверьте параметры волос") }
        }
    }
}
