import Foundation
import DinnerKit

/// Believable sample data for screenshots, the UI tests and previews. Dates are relative to today,
/// so "Upcoming" always has dinners in it.
enum SampleData {
    static func state(today: String) -> DinnerState {
        let d = { (n: Int) in addDays(today, n) }
        let saturday: String = {
            let w = weekday(of: today) ?? 7
            return addDays(today, (7 - w + 7) % 7 == 0 ? 7 : (7 - w + 7) % 7)
        }()
        let family = "family-member"
        let recipes: [Recipe] = [
            Recipe(id: "gravlax", name: "Gravlax with Dill & Mustard Sauce", course: "Starter", category: "Appy", mainIngredient: "salmon", style: 3,
                   complexity: 2, prep: "0:30", cook: "0:00", total: "0:30",
                   ingredients: ["1 lb very fresh salmon fillet, skin on", "3 Tbsp coarse salt", "2 Tbsp sugar", "1 large bunch dill", "SAUCE:",
                                 "2 Tbsp Dijon mustard", "1 Tbsp honey", "3 Tbsp oil"],
                   instructions: "Mix the salt and sugar. Lay the salmon skin side down and cover with the mixture and the dill.\n\nWrap tightly and refrigerate for two days, turning twice.\n\nWhisk the sauce ingredients. Slice the salmon thinly on the bias.",
                   cuisine: "Scandinavian", source: "Mom’s binder", stars: 4.5, notes: "Start on Thursday for a Saturday dinner."),
            Recipe(id: "soup", name: "Chilled Pea & Mint Soup", course: "Soup", category: "Veggie", mainIngredient: "peas", style: 2, complexity: 1,
                   prep: "0:10", cook: "0:15", total: "0:25", ingredients: ["4 cups frozen peas", "1 shallot", "3 cups chicken stock", "1 handful mint", "½ cup cream"],
                   instructions: "Soften the shallot. Add stock and peas and simmer five minutes.\n\nBlend with the mint, stir in the cream and chill.",
                   cuisine: "French", source: "Summer file", stars: 4),
            Recipe(id: "wellington", name: "Beef Wellington", course: "Main", category: "Entrée", mainIngredient: "beef tenderloin", style: 3, complexity: 3,
                   prep: "0:45", cook: "0:40", total: "1:25",
                   ingredients: ["2 lb beef tenderloin", "1 lb mushrooms, finely chopped", "8 slices prosciutto", "1 sheet puff pastry", "2 egg yolks"],
                   instructions: "Sear the beef on all sides and brush with mustard.\n\nCook the mushrooms until dry. Lay out the prosciutto, spread with mushrooms and roll the beef inside.\n\nWrap in pastry, glaze with yolk and bake at 425°F for 35–40 minutes.",
                   cuisine: "Traditional", source: "Christmas cards", stars: 5, notes: "Rest ten minutes before slicing.", authorID: family, authorName: "Joan"),
            Recipe(id: "lamb", name: "Arni Kleftiko", course: "Main", category: "Entrée", mainIngredient: "lamb shoulder", style: 3, complexity: 2,
                   prep: "0:20", cook: "3:30", total: "3:50", ingredients: ["4 lb lamb shoulder", "6 cloves garlic", "2 lemons", "1 Tbsp oregano", "2 lb potatoes"],
                   instructions: "Rub the lamb with garlic, lemon and oregano. Wrap with the potatoes in parchment.\n\nRoast low and slow at 325°F until it falls apart.",
                   cuisine: "Greek", source: "Cyprus trip", stars: 5),
            Recipe(id: "risotto", name: "Wild Mushroom Risotto", course: "Main", category: "Starch", mainIngredient: "arborio rice", style: 2, complexity: 2,
                   prep: "0:15", cook: "0:30", total: "0:45", ingredients: ["1½ cups arborio rice", "1 lb mixed mushrooms", "5 cups stock", "½ cup parmesan"],
                   instructions: "Toast the rice, add stock a ladle at a time, fold in the mushrooms and parmesan.", cuisine: "Italian", source: "Cooking class", stars: 4),
            Recipe(id: "potatoes", name: "Garlic Smashed Potatoes", course: "Side", category: "Starch", mainIngredient: "potatoes", style: 1, complexity: 1,
                   prep: "0:10", cook: "0:35", total: "0:45", ingredients: ["2 lb red potatoes", "4 cloves garlic", "½ cup sour cream"],
                   instructions: "Boil, smash with garlic and sour cream, season well.", cuisine: "Traditional", source: "Mom’s binder", stars: 4),
            Recipe(id: "beans", name: "Maple Green Beans with Almonds", course: "Side", category: "Veggie", mainIngredient: "green beans", style: 2, complexity: 1,
                   prep: "0:05", cook: "0:10", total: "0:15", ingredients: ["1 lb green beans", "2 Tbsp maple syrup", "⅓ cup sliced almonds"],
                   instructions: "Blanch the beans; toss with toasted almonds and maple.", cuisine: "Traditional", stars: 3.5, authorID: family, authorName: "Joan"),
            Recipe(id: "prawns", name: "Prawn Cocktail", course: "Starter", category: "Appy", mainIngredient: "prawns", style: 2, complexity: 1,
                   prep: "0:15", total: "0:15", ingredients: ["1 lb cooked prawns", "½ cup mayonnaise", "2 Tbsp ketchup", "1 lemon"],
                   instructions: "Mix the sauce and spoon over the prawns on shredded lettuce.", cuisine: "Retro", stars: 3),
            Recipe(id: "tart", name: "Lemon Tart", course: "Dessert", category: "Dessert", mainIngredient: "lemons", style: 3, complexity: 2,
                   prep: "0:30", cook: "0:40", total: "1:10", ingredients: ["1 sweet pastry shell", "4 lemons", "5 eggs", "1 cup sugar", "¾ cup cream"],
                   instructions: "Whisk the filling, pour into the blind-baked shell and bake at 300°F until just set.", cuisine: "French", source: "Paris notebook", stars: 4.5),
            Recipe(id: "pie", name: "Pecan Pie", course: "Dessert", category: "Dessert", mainIngredient: "pecans", style: 2, complexity: 2,
                   prep: "0:20", cook: "0:55", total: "1:15", ingredients: ["1 pie shell", "1½ cups pecans", "3 eggs", "1 cup corn syrup"],
                   instructions: "Fill the shell and bake at 350°F for 55 minutes.", cuisine: "Southern", source: "Aunt May", stars: 5),
            Recipe(id: "pavlova", name: "Pavlova with Summer Berries", course: "Dessert", category: "Dessert", mainIngredient: "egg whites", style: 3,
                   complexity: 2, prep: "0:20", cook: "1:30", total: "1:50", ingredients: ["4 egg whites", "1 cup sugar", "1 cup cream", "2 cups berries"],
                   instructions: "Whip, shape and bake low; top with cream and berries.", cuisine: "Australian", stars: 4.5, authorID: family, authorName: "Joan"),
            Recipe(id: "salad", name: "Pear & Walnut Salad", course: "Salad", category: "Veggie", mainIngredient: "pears", style: 2, complexity: 1,
                   prep: "0:10", total: "0:10", ingredients: ["2 ripe pears", "½ cup walnuts", "4 cups greens", "2 oz blue cheese"],
                   instructions: "Toss and dress with a sherry vinaigrette.", cuisine: "French", stars: 4),
        ]
        let guests: [Guest] = [
            Guest(id: "margaret", name: "Margaret Ellis", drinks: "Gin & tonic", likes: "Anything lemon", dislikes: ["mushrooms"], notes: "Prefers to sit near the window.",
                  favorites: ["tart"]),
            Guest(id: "david", name: "David Okafor", drinks: "Red wine, Rioja", likes: "Slow-cooked lamb", allergies: ["shellfish"], favorites: ["lamb"]),
            Guest(id: "priya", name: "Priya Shah", drinks: "Sparkling water", dislikes: ["coriander"], allergies: ["tree nuts"], notes: "Doesn’t drink alcohol."),
            Guest(id: "tom", name: "Tom & Ruth Baker", drinks: "Dry white", likes: "Dessert first", notes: "Ruth is gluten-sensitive but eats pastry in small amounts."),
            Guest(id: "sophie", name: "Sophie Laurent", drinks: "Champagne", likes: "Fish", dislikes: ["olives"]),
            Guest(id: "james", name: "James Whitfield", drinks: "Scotch, neat", favorites: ["pie"]),
        ]
        let events: [DinnerEvent] = [
            DinnerEvent(id: "upcoming", date: saturday, time: "19:00", title: "Margaret’s birthday", guestIds: ["margaret", "david", "priya"],
                        dishes: [MenuEntry(dishId: "prawns"), MenuEntry(dishId: "lamb"), MenuEntry(dishId: "potatoes"), MenuEntry(dishId: "tart")],
                        beverages: "Prosecco on arrival, Rioja with the lamb"),
            DinnerEvent(id: "nextmonth", date: d(24), time: "18:30", title: "Book club supper", guestIds: ["sophie", "tom"],
                        dishes: [MenuEntry(dishId: "soup"), MenuEntry(dishId: "pavlova")]),
            DinnerEvent(id: "past1", date: d(-21), time: "19:30", title: "Sunday roast", guestIds: ["margaret", "tom", "james"],
                        dishes: [MenuEntry(dishId: "wellington", reception: .hit, note: "Perfectly pink"), MenuEntry(dishId: "beans", reception: .ok),
                                 MenuEntry(dishId: "pie", reception: .hit)],
                        beverages: "Claret", worked: "Starting with drinks in the garden", didnt: "Too much food: halve the potatoes"),
            DinnerEvent(id: "past2", date: d(-63), time: "19:00", title: "Harvest dinner", guestIds: ["david", "priya", "sophie"],
                        dishes: [MenuEntry(dishId: "gravlax", reception: .hit), MenuEntry(dishId: "risotto", reception: .ok, note: "Needed more salt"),
                                 MenuEntry(dishId: "tart", reception: .hit)],
                        beverages: "Chablis", worked: "Gravlax made two days ahead"),
            DinnerEvent(id: "past3", date: d(-140), title: "Neighbours over", guestIds: ["james", "tom"],
                        dishes: [MenuEntry(dishId: "salad", reception: .ok), MenuEntry(dishId: "lamb", reception: .hit)]),
        ]
        let credited = recipes.map { $0.credited(replacing: nil, savedBy: "Ian") }
        return DinnerState(guests: guests, recipes: credited, events: events)
    }
}
