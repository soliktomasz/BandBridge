import HealthKit

/// Maps Mi Fitness sport category strings to HealthKit workout activity types + display titles.
enum SportTypeMapper {
    struct Mapping: Equatable { let title: String; let type: HKWorkoutActivityType }

    private static let exact: [String: (String, HKWorkoutActivityType)] = [
        // Running / walking
        "outdoor_running": ("Outdoor Running", .running), "indoor_running": ("Indoor Running", .running),
        "playground_running": ("Track Running", .running), "race_walking": ("Race Walking", .walking),
        "outdoor_walking": ("Outdoor Walking", .walking), "indoor_walking": ("Indoor Walking", .walking),
        "walking_machine": ("Treadmill Walk", .walking), "outdoor_hiking": ("Hiking", .hiking),
        "cross_hiking": ("Cross Hiking", .hiking), "trail_run": ("Trail Running", .running),
        // Cycling
        "outdoor_riding": ("Outdoor Cycling", .cycling), "indoor_riding": ("Indoor Cycling", .cycling),
        "spinning": ("Spinning", .cycling), "bmx": ("BMX", .cycling), "atv": ("ATV", .other),
        // Swimming / water
        "pool_swimming": ("Pool Swimming", .swimming), "open_swimming": ("Open Water Swimming", .swimming),
        "fancy_swimming": ("Artistic Swimming", .swimming), "web_swimming": ("Fin Swimming", .swimming),
        "water_polo": ("Water Polo", .waterPolo), "snorkeling": ("Snorkeling", .waterSports),
        "freediving": ("Freediving", .underwaterDiving), "instrument_diving": ("Scuba Diving", .underwaterDiving),
        "recreational_scuba_diving": ("Scuba Diving", .underwaterDiving), "surfing": ("Surfing", .surfingSports),
        "indoor_surfing": ("Indoor Surfing", .surfingSports), "kite_surfing": ("Kite Surfing", .surfingSports),
        "paddle_board": ("Paddle Board", .paddleSports), "canoeing": ("Canoeing", .paddleSports),
        "kayak_rafting": ("Kayaking", .paddleSports), "rowing": ("Rowing", .rowing),
        "rowing_machine": ("Rowing Machine", .rowing), "dragon_boat": ("Dragon Boat", .paddleSports),
        "sailboat": ("Sailing", .sailing), "motorboat": ("Motorboat", .waterSports), "aquatic_sport": ("Aquatic Sport", .waterSports),
        // Strength / gym
        "strength_training": ("Strength Training", .traditionalStrengthTraining),
        "weight_lifting": ("Weightlifting", .traditionalStrengthTraining),
        "barbell_training": ("Barbell Training", .traditionalStrengthTraining),
        "dumbbell_training": ("Dumbbell Training", .traditionalStrengthTraining),
        "dead_lift": ("Deadlift", .traditionalStrengthTraining), "core_training": ("Core Training", .coreTraining),
        "functional_training": ("Functional Training", .functionalStrengthTraining),
        "physical_training": ("Physical Training", .functionalStrengthTraining),
        "upper_limb_training": ("Upper Body Training", .traditionalStrengthTraining),
        "lower_limb_training": ("Lower Body Training", .traditionalStrengthTraining),
        "back_training": ("Back Training", .traditionalStrengthTraining), "waist_training": ("Core / Waist Training", .coreTraining),
        "abdwheel_training": ("Ab Wheel", .coreTraining), "sit_ups": ("Sit-ups", .coreTraining),
        "high_bar": ("High Bar", .gymnastics), "parallel_bars": ("Parallel Bars", .gymnastics),
        "battle_rope": ("Battle Rope", .functionalStrengthTraining), "wall_ball": ("Wall Ball", .functionalStrengthTraining),
        // Cardio machines
        "elliptical_trainer": ("Elliptical", .elliptical), "climb_stairs": ("Stair Climbing", .stairClimbing),
        "climbing_machine": ("Stair Machine", .stairs), "stepper": ("Stepper", .stepTraining),
        "step_training": ("Step Training", .stepTraining), "indoor_fitness": ("Indoor Fitness", .mixedCardio),
        "free_training": ("Free Training", .mixedCardio), "cross_fit": ("CrossFit", .crossTraining),
        "high_interval_training": ("HIIT", .highIntensityIntervalTraining), "mixed_aerobics": ("Aerobics", .mixedCardio),
        "aerobics": ("Aerobics", .mixedCardio), "group_callisthenics": ("Group Calisthenics", .crossTraining),
        // Mind / body
        "yoga": ("Yoga", .yoga), "pilates": ("Pilates", .pilates), "taichi": ("Tai Chi", .taiChi),
        "flexibility_training": ("Flexibility", .flexibility), "stretch": ("Stretching", .flexibility),
        // Martial arts
        "martial_arts": ("Martial Arts", .martialArts), "boxing": ("Boxing", .boxing), "kickboxing": ("Kickboxing", .kickboxing),
        "muay_thai": ("Muay Thai", .kickboxing), "karate": ("Karate", .martialArts), "judo": ("Judo", .martialArts),
        "jiujitsu": ("Jiu-Jitsu", .martialArts), "taekwondo": ("Taekwondo", .martialArts), "fencing": ("Fencing", .fencing),
        "wrestling": ("Wrestling", .wrestling), "free_sparring": ("Sparring", .martialArts), "swordswanship": ("Kendo", .martialArts),
        // Team / ball
        "basketball": ("Basketball", .basketball), "football": ("Soccer", .soccer), "futsal": ("Futsal", .soccer),
        "beach_football": ("Beach Soccer", .soccer), "volleyball": ("Volleyball", .volleyball),
        "beach_volleyball": ("Beach Volleyball", .volleyball), "baseball": ("Baseball", .baseball), "softball": ("Softball", .softball),
        "cricket": ("Cricket", .cricket), "rugby": ("Rugby", .rugby), "handball": ("Handball", .handball),
        "hockey": ("Hockey", .hockey), "puck": ("Ice Hockey", .hockey), "dodgeball": ("Dodgeball", .play),
        // Racket
        "badminton": ("Badminton", .badminton), "tennis": ("Tennis", .tennis), "pingpong": ("Table Tennis", .tableTennis),
        "squash": ("Squash", .squash),
        // Dance
        "dance": ("Dance", .socialDance), "ballet": ("Ballet", .socialDance), "ballroom_dance": ("Ballroom Dance", .socialDance),
        "belly_dance": ("Belly Dance", .socialDance), "break_dance": ("Breakdance", .cardioDance), "hip_hop_dance": ("Hip Hop", .cardioDance),
        "jazz": ("Jazz Dance", .socialDance), "latin_dance": ("Latin Dance", .socialDance), "modern_dance": ("Modern Dance", .socialDance),
        "national_dance": ("Folk Dance", .socialDance), "square_dance": ("Square Dance", .socialDance),
        "street_dance": ("Street Dance", .cardioDance), "zumba": ("Zumba", .cardioDance), "pole_dance": ("Pole Dance", .socialDance),
        "switch_just_dance": ("Just Dance", .fitnessGaming), "passion_cheer": ("Cheerleading", .socialDance),
        // Climb / outdoor
        "rock_climbing": ("Rock Climbing", .climbing), "outdoor_rock_climbing": ("Outdoor Climbing", .climbing),
        "indoor_rock_climbing": ("Indoor Climbing", .climbing), "climbing": ("Climbing", .climbing),
        "paraglider": ("Paragliding", .other), "parkour": ("Parkour", .crossTraining),
        // Winter
        "snowboarding": ("Snowboarding", .snowboarding), "parallel_skiing": ("Skiing", .downhillSkiing),
        "backcountry_skiing": ("Cross-Country Skiing", .crossCountrySkiing), "snow_sports": ("Snow Sports", .snowSports),
        "sled": ("Sledding", .snowSports), "snowmobile": ("Snowmobile", .snowSports), "snow_car": ("Snow Vehicle", .snowSports),
        "curling": ("Curling", .curling), "ice_skating": ("Ice Skating", .skatingSports), "indoor_skating": ("Indoor Skating", .skatingSports),
        "outdoor_skating": ("Outdoor Skating", .skatingSports), "skate": ("Skating", .skatingSports), "roller_skating": ("Roller Skating", .skatingSports),
        // Other
        "golf": ("Golf", .golf), "archery": ("Archery", .archery), "bowling": ("Bowling", .bowling), "frisbee": ("Frisbee", .discSports),
        "gymnastics": ("Gymnastics", .gymnastics), "track_and_field": ("Track and Field", .trackAndField),
        "triathlon": ("Triathlon", .mixedCardio), "equestrian": ("Equestrian", .equestrianSports),
        "horse_riding": ("Horse Riding", .equestrianSports), "fishing": ("Fishing", .fishing),
        "rope_skipping": ("Jump Rope", .jumpRope), "bobby_jump": ("Jump Rope", .jumpRope), "hula_hoop": ("Hula Hoop", .play),
        "darts": ("Darts", .play), "billiards": ("Billiards", .play), "chess": ("Chess", .play), "board_game": ("Board Game", .play),
        "esport": ("E-Sports", .fitnessGaming), "e_sports": ("E-Sports", .fitnessGaming), "motion_sensing_game": ("Motion Game", .fitnessGaming),
        "foosball": ("Table Football", .play), "gateball": ("Gateball", .play), "bocci": ("Bocce", .play),
        "sepak_takraw": ("Sepak Takraw", .play), "shuttlecock": ("Shuttlecock", .play), "shuttlecock_kicking": ("Jianzi", .play),
        "footbag": ("Footbag", .play), "tug_of_war": ("Tug of War", .play), "swing": ("Swing", .golf),
        "unknown": ("Workout", .other), "workout": ("Workout", .other),
    ]

    static func normalizeKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: "[^a-z0-9_]", with: "", options: .regularExpression)
    }

    static func map(_ activity: String) -> Mapping {
        let key = normalizeKey(activity)
        if let (t, type) = exact[key] { return Mapping(title: t, type: type) }
        func has(_ p: String...) -> Bool { p.contains { key.contains($0) } }
        let title = titleize(activity)
        let type: HKWorkoutActivityType
        if has("run", "jog") { type = .running }
        else if has("walk") { type = .walking }
        else if has("hik") { type = .hiking }
        else if has("cycl", "bik", "rid") { type = .cycling }
        else if has("swim") { type = .swimming }
        else if has("ellipt") { type = .elliptical }
        else if has("row") { type = .rowing }
        else if has("yoga") { type = .yoga }
        else if has("pilates") { type = .pilates }
        else if has("hiit", "interval") { type = .highIntensityIntervalTraining }
        else if has("strength", "weight", "gym", "barbell", "dumbbell") { type = .traditionalStrengthTraining }
        else if has("climb", "boulder") { type = .climbing }
        else if has("stair") { type = .stairClimbing }
        else if has("dance", "zumba") { type = .socialDance }
        else if has("box") { type = .boxing }
        else if has("martial", "karate", "judo", "taekwondo") { type = .martialArts }
        else if has("ski") && has("board") { type = .snowboarding }
        else if has("ski") { type = .downhillSkiing }
        else if has("skate") { type = .skatingSports }
        else if has("basket") { type = .basketball }
        else if has("soccer", "football") && !has("american") { type = .soccer }
        else if has("tennis") && has("table", "ping") { type = .tableTennis }
        else if has("tennis") { type = .tennis }
        else if has("badminton") { type = .badminton }
        else if has("golf") { type = .golf }
        else if has("volleyball") { type = .volleyball }
        else if has("surf") { type = .surfingSports }
        else if has("dive", "scuba") { type = .underwaterDiving }
        else if has("stretch", "flex") { type = .flexibility }
        else if has("rope") { type = .jumpRope }
        else { type = .other }
        return Mapping(title: title, type: type)
    }

    static func titleize(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        guard !cleaned.isBlank else { return "Workout" }
        return cleaned.split(whereSeparator: \.isWhitespace).map { $0.lowercased().prefix(1).uppercased() + $0.lowercased().dropFirst() }
            .joined(separator: " ")
    }
}
