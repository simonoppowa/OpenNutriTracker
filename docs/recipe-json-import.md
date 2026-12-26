# Recipe JSON import

The file that **Settings → Import Custom Food Data → JSON → Import recipes
(json)** reads. It is meant to be written by hand, by a script or by another
app. It is not the backup format; that one is in
[export-format.md](export-format.md).

The top level is one recipe, or an array of recipes. **Sample recipes (json)**
in the same dialog saves a file to start from.

```json
{
  "name": "Kerala Chicken Biriyani",
  "description": "Sunday version",
  "servings": 6,
  "totalWeight": 1500,
  "tags": ["dinner"],
  "imageUrl": "https://example.com/images/chicken-biriyani.jpg",
  "ingredients": [
    {
      "name": "Basmati rice",
      "amount": 400,
      "unit": "g",
      "kcalPer100": 350,
      "carbsPer100": 78,
      "proteinPer100": 8,
      "fatPer100": 1
    }
  ]
}
```

| Recipe field | Required | Notes |
| --- | --- | --- |
| `name` | yes | |
| `ingredients` | yes | At least one |
| `description` | no | |
| `servings` | no | Number of servings in the whole recipe |
| `totalWeight` | no | Grams. Left out, it is the sum of the ingredients |
| `tags` | no | List of texts |
| `imageUrl` | no | See below |

| Ingredient field | Required | Notes |
| --- | --- | --- |
| `name`, `unit` | yes | |
| `amount` | yes | More than 0, in `unit`. See below for the units |
| `kcalPer100` | yes | Per 100 g |
| `carbsPer100`, `proteinPer100`, `fatPer100` | no | Grams per 100 g |

`unit` is one of `g`, `kg`, `mg`, `ml`, `cl`, `dl`, `l`, `oz` and `fl oz`,
written exactly like that. 1 ml counts as 1 g. Any other unit is accepted but
counts as 0 g, so the ingredient adds no weight and no calories. That includes
`serving` and `cup`: convert those first.

A recipe with an error is skipped and named in the result. The others are
imported. Two mistakes reject the whole file: text that is not valid JSON, and
an array entry that is not an object.

## `imageUrl`

A link to a photo of the recipe. An empty value is the same as none.

- **The app asks first.** It lists the servers the file links to. The photos
  can be downloaded, the recipes imported without them, or the import
  cancelled. Until the answer, no server is contacted and nothing is saved.
- **Each photo is downloaded once**, during the import, and stored like a photo
  added in the app. The link itself is not kept.
- **A photo that fails never costs the recipe.** It is imported without one,
  and the result says why.

The link comes from whoever wrote the file, so a photo is refused when:

| Rule | Where |
| --- | --- |
| The link, or a redirect, is not a complete `https://` address, contains a user name or password, or has a server name with characters other than plain ASCII (write `xn--ksekuchen-v2a.example`, not `käsekuchen.example`) | `RecipePhotoDownloader.parseUrl` |
| The server, or one it redirects to, is on a private, local or reserved address | [`public_destination_guard.dart`](../lib/core/utils/public_destination_guard.dart) |
| It redirects more than 5 times, or takes more than 15 seconds. All photos of one file together get 2 minutes | [`recipe_photo_downloader.dart`](../lib/core/utils/recipe_photo_downloader.dart), `ImportRecipesJsonUsecase` |
| It is larger than 10 MB or 25 megapixels | `RecipePhotoDownloader` |
| It is not a JPEG, PNG, WebP or GIF that can be decoded | `RecipePhotoDownloader` |

What the server receives is the request for the photo, the device's IP address,
and the app's name with a link to its source code. No app version, platform,
cookie or identifier is sent.
