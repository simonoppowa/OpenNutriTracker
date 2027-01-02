# Importing recipes from a recipe manager

**Settings → Import Custom Food Data → JSON → Import recipes (json)** reads two
kinds of file: the app's own recipe JSON, which carries nutrition per
ingredient and is saved straight away, and files other recipe managers write,
which this page describes. The app tells them apart by their content.

The app can also read recipes straight from [your own Mealie
server](#from-your-own-mealie-server). It does not open web pages or keep
recipes in sync.

## Which files work

The shared format is a schema.org [`Recipe`](https://schema.org/Recipe) in
JSON (JSON-LD). The file has to end in `.json`.

| Source | Shape | Checked against |
| --- | --- | --- |
| Nextcloud Cookbook | One `Recipe` object per `recipe.json` | Its [API schema](https://github.com/nextcloud/cookbook/blob/master/docs/dev/api/0.1.3/objects.yaml) |
| RecipeSage | *Export → JSON-LD*: `{"recipes": [Recipe, …]}` | Its [exporter](https://github.com/julianpoy/RecipeSage/blob/master/packages/util/server/src/general/queue/export/handlers/jsonldExportJobHandler.ts) |
| Mealie | A recipe's JSON export. Same field names, but no `@type`, and ingredients as objects with `quantity`, `unit`, `food` and `note` | Its [recipe schema](https://github.com/mealie-recipes/mealie/tree/mealie-next/mealie/schema/recipe) |
| Anything else | One `Recipe`, a list of them, or an `@graph` that holds some | schema.org |

These were checked against the tools' documentation and source, not with files
exported from a running installation. Zip archives have to be unpacked first.

## What is read

| Field | Use |
| --- | --- |
| `name` | Required. |
| `recipeIngredient` | Required. A list of texts or objects, or one text with a line per ingredient or commas between them. A line that ends in a colon ("For the dough:") is a heading and is skipped. |
| `description` | Kept. |
| `recipeYield`, Mealie's `recipeServings` | Fills in the servings when it holds exactly one whole number, or a plain number next to a text. The original text is shown next to the field. If Mealie states `recipeServings`, only that counts: with 0 servings and a yield of "12 cookies" the field stays empty. |
| `nutrition` | `calories` (kcal or kJ), carbohydrate, fat, protein, sugar, saturated fat and fibre. Offered as an alternative, see below. Figures per 100 g and unclear ones (`1.200 kcal` is 1200 in German and 1.2 in English) are not used. |

Everything else is ignored: images, links, instructions, times, ratings.
Nothing in the file is downloaded or run.

Limits: 10 MB per file, 2,000 recipes per file, 100 ingredients per recipe.
Longer texts are cut and end in "…". An entry without a name or ingredients is
listed as a problem, and the rest of the file stays usable.

## From your own Mealie server

**Settings → Recipes from Mealie**, or **+** on the recipes page, lists the
recipes of a [Mealie](https://github.com/mealie-recipes/mealie) server you run.
Opening one leads to the same check as a recipe from a file.

You need the server's address and an API token. In Mealie, open your profile,
then **API Tokens**. The entry is only there with *Show advanced features*
turned on in the profile settings. Mealie has no read-only tokens: a token can
do whatever your account can, so make one just for the app and delete it in
Mealie if you stop using it.

The app only reads, and only when you test the connection, open or search the
list, or open a recipe:

| Request | When | Token sent |
| --- | --- | --- |
| `GET /api/app/about` | First, when you test the connection | No |
| `GET /api/recipes?page&perPage&orderBy&orderDirection&search` | Testing, opening or searching the list, *Show more* | Yes |
| `GET /api/recipes/{slug}` | Opening a recipe | Yes |

**Versions:** Mealie 1.0 or newer. The requests and the fields the app reads
were compared in Mealie's source from v1.0.0 to v3.33.0, not tried against a
running server. Before 2.3, Mealie stores servings only as text, which the app
reads if it holds one whole number. Before 3.1, a recipe could have amounts
switched off. Mealie then stores a quantity of 1 that means nothing, and the app
leaves it out.

**The search is Mealie's.** It looks at names, descriptions and ingredients,
and with several words it can find recipes that have only one of them.

**Address and token** are kept in the Android Keystore / iOS Keychain, one entry
per profile, and are in no export and no log. *Remove address and token*,
resetting the profile and deleting it remove them. The token is only ever sent
to the address you entered. Change the address, even only its path, and the app
asks for the token again:

- Redirects are not followed. Enter the final address.
- `http://` works for private addresses only, such as `192.168.…`, and the app
  asks first. Everything else needs `https://`.
- Certificates are checked. A self-signed one is refused, and there is no
  setting to accept it.
- A login page in front of Mealie (Authelia, Cloudflare Access) is not
  supported.

A reply may have 5 MB and take 20 seconds. A recipe that contains another recipe
gets one row for it, for which you choose a food or leave it out. Photos are not
imported.

## Checking a recipe

Nothing is saved until you press **Save Recipe** on a recipe you opened.

Opening a recipe searches each ingredient's name in your food databases, like
typing it into the food search would. Only the name is sent ("Olivenöl"), not
the amount, the recipe's name or its description. Recipes you do not open are
not searched for.

Each ingredient then shows the text from the file, the food and the amount. It
is settled without your help only when the food is a good match, has every word
of the ingredient in its name, and the amount is certain:

- a stated weight (`200 g`, `8 oz`),
- a stated volume of a food that is measured in ml,
- a teaspoon, tablespoon or cup, if the food database knows what one weighs for
  that food.

Everything else waits for you: weak matches, pieces (`2 eggs`), a volume of
something solid, ranges (`2-3`), amounts in two parts (`1 lb 8 oz`), `about 200
g`, a line with a second number in it, `1.000 g` (one gram or a thousand), foods
without a calorie value, and amounts nobody knows the weight of. You can
confirm the row, set an amount, choose another food, or leave it out.

A food's state is only as exact as its name: `200 g rice` can match cooked rice.
Each row shows the food's name and calories, so look for that.

What you leave out does not count in the nutrition. It is listed in the saved
recipe's description under "Not counted in the nutrition".

## Using the figures from the recipe

If the recipe states calories, you can use its figures instead of matching foods.
They are the source's own and are labelled that way. The app stores nutrition
per 100 g, so it asks for the weight of one serving unless the file states it.
The recipe is saved with a single ingredient that carries the figures, and the
ingredient list goes into the description.

## Importing a file again

A recipe that was imported from the same name and ingredients, or has the name
of one of your recipes, is marked in the list. Saving it asks first and creates
a second copy only if you say so. Existing recipes are never changed.
