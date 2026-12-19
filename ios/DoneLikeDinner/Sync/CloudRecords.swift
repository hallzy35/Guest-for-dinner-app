import CloudKit
import DinnerKit

// How each record is laid out in CloudKit. Must match ios/CloudKit/schema.ckdb.
//
// Private database, zone "Dinners":  Guest (recordName "G_<id>"), DinnerEvent ("E_<id>")
// Public database, default zone:     Recipe (recordName "<id>")

enum CloudSchema {
    static let zoneID = CKRecordZone.ID(zoneName: "Dinners", ownerName: CKCurrentUserDefaultName)
    static let guestType = "Guest"
    static let eventType = "DinnerEvent"
    static let recipeType = "Recipe"

    static func recordID(_ kind: DinnerStore.PrivateKind, _ id: String) -> CKRecord.ID {
        CKRecord.ID(recordName: (kind == .guest ? "G_" : "E_") + id, zoneID: zoneID)
    }

    static func parse(_ recordID: CKRecord.ID) -> (DinnerStore.PrivateKind, String)? {
        let name = recordID.recordName
        if name.hasPrefix("G_") { return (.guest, String(name.dropFirst(2))) }
        if name.hasPrefix("E_") { return (.event, String(name.dropFirst(2))) }
        return nil
    }
}

extension CKRecord {
    /// A record that keeps the server's change tag from last time, so saves don't conflict needlessly.
    static func restoring(_ systemFields: Data?, type: String, id: CKRecord.ID) -> CKRecord {
        if let systemFields, let coder = try? NSKeyedUnarchiver(forReadingFrom: systemFields) {
            coder.requiresSecureCoding = true
            defer { coder.finishDecoding() }
            if let record = CKRecord(coder: coder), record.recordID == id { return record }
        }
        return CKRecord(recordType: type, recordID: id)
    }

    var systemFieldsData: Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    fileprivate func string(_ key: String) -> String { self[key] as? String ?? "" }
    fileprivate func list(_ key: String) -> [String] { self[key] as? [String] ?? [] }
    fileprivate func setList(_ value: [String], _ key: String) { self[key] = value.isEmpty ? nil : value as CKRecordValue }
}

extension Guest {
    func write(to r: CKRecord) {
        r["name"] = name
        r["drinks"] = drinks
        r["likes"] = likes
        r["notes"] = notes
        r.setList(dislikes, "dislikes")
        r.setList(allergies, "allergies")
        r.setList(favorites, "favorites")
        r["updatedAt"] = updatedAt
    }

    init?(record r: CKRecord) {
        guard let (kind, id) = CloudSchema.parse(r.recordID), kind == .guest else { return nil }
        self.init(id: id, name: r.string("name"), drinks: r.string("drinks"), likes: r.string("likes"), dislikes: r.list("dislikes"),
                  allergies: r.list("allergies"), notes: r.string("notes"), favorites: r.list("favorites"), updatedAt: r["updatedAt"] as? String)
    }
}

extension DinnerEvent {
    func write(to r: CKRecord) {
        r["date"] = date
        r["time"] = time
        r["title"] = title
        r.setList(guestIds, "guestIds")
        // The menu travels as one JSON string so a dinner always syncs whole.
        r["menu"] = (try? String(data: JSONEncoder().encode(dishes), encoding: .utf8)) ?? "[]"
        r["beverages"] = beverages
        r["worked"] = worked
        r["didnt"] = didnt
        r["notes"] = notes
        r.setList(have, "have")
        r["updatedAt"] = updatedAt
    }

    init?(record r: CKRecord) {
        guard let (kind, id) = CloudSchema.parse(r.recordID), kind == .event else { return nil }
        let menu = (r["menu"] as? String).flatMap { try? JSONDecoder().decode([MenuEntry].self, from: Data($0.utf8)) } ?? []
        self.init(id: id, date: r.string("date"), time: r.string("time"), title: r.string("title"), guestIds: r.list("guestIds"),
                  dishes: menu, beverages: r.string("beverages"), worked: r.string("worked"), didnt: r.string("didnt"),
                  notes: r.string("notes"), have: r.list("have"), updatedAt: r["updatedAt"] as? String)
    }
}

extension Recipe {
    func write(to r: CKRecord) {
        r["name"] = name
        r["nameKey"] = norm(name) // for finding a recipe by name
        r["course"] = course
        r["category"] = category
        r["mainIngredient"] = mainIngredient
        r["style"] = Int64(style)
        r["complexity"] = Int64(complexity)
        r["prep"] = prep
        r["cook"] = cook
        r["total"] = total
        r.setList(ingredients, "ingredients")
        r["instructions"] = instructions
        r["cuisine"] = cuisine
        r["source"] = source
        r["stars"] = stars
        r["notes"] = notes
        r["authorName"] = authorName
        r["archived"] = Int64(archived ? 1 : 0)
        r["updatedAt"] = updatedAt
    }

    /// `me` is this person's user record name, so their own recipes are recognised as theirs.
    init(record r: CKRecord, me: String?) {
        var creator = r.creatorUserRecordID?.recordName
        if creator == CKCurrentUserDefaultName { creator = me ?? Profile.currentUserMarker }
        self.init(id: r.recordID.recordName, name: r.string("name"), course: r.string("course"), category: r.string("category"),
                  mainIngredient: r.string("mainIngredient"), style: Int(r["style"] as? Int64 ?? 0),
                  complexity: Int(r["complexity"] as? Int64 ?? 0), prep: r.string("prep"), cook: r.string("cook"), total: r.string("total"),
                  ingredients: r.list("ingredients"), instructions: r.string("instructions"), cuisine: r.string("cuisine"),
                  source: r.string("source"), stars: r["stars"] as? Double ?? 0, notes: r.string("notes"),
                  updatedAt: r["updatedAt"] as? String, authorID: creator, authorName: r["authorName"] as? String,
                  archived: (r["archived"] as? Int64 ?? 0) != 0)
    }
}
