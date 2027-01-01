# Automatic export to Nextcloud or another WebDAV server

**Settings → Automatic export → Export to Nextcloud or WebDAV** keeps one
up-to-date export of your diary in a folder on your own server (#585). It is off
by default, and each profile has its own server and its own file.

**The app does not encrypt the file.** Whoever runs the server can read it, and
so can anyone else with access to the folder.

## Setting it up

1. On the server, create a folder for the export. The app does not create one.
2. Create an app password. In Nextcloud: **Personal settings → Security**. You
   can revoke it there later without changing your own password.
3. In the app, enter the address of that folder, your user name and the app
   password. In Nextcloud the WebDAV address is under **Files → Files settings →
   WebDAV**. Add the name of the folder:
   `https://cloud.example/remote.php/dav/files/anna/Diary/`
4. Press **Test and turn on**. The app writes, renames and deletes a small file
   of its own, `opennutritracker-test-<8 characters>.txt`. Nothing is stored and
   nothing is exported unless all of that works.

The server has to support WebDAV, including renaming a file (`MOVE`), and take a
user name and password by Basic authentication. A certificate the phone does not
trust is refused; there is no way to skip that check. `http://` works only for
private addresses such as `192.168.1.5`. A redirect is never followed, so enter
the final address.

## What is in the file

`opennutritracker-export-<8 characters>.zip`, in the
[export format](export-format.md) of **Settings → Export**, photos included.

**Nothing read from Apple Health or Health Connect is in it.** The app promises
that none of it leaves the phone, so these are left out:

- imported workouts, and copies you made of them in the Diary
- the energy they added to the goals of their day
- the list of imported workouts you deleted (`health_deletions.json`)

Your own activities are in it. The export to a folder on the device has all of
it.

## When it is sent

- once when you turn it on, and when you press **Export now**
- 15 seconds after the last change, when you leave the app, and when you switch
  profiles, if something changed since the last export

Every export sends the whole file, also over mobile data. After a failure the
app tries again at the next of these moments, except when the server refused the
login: many servers lock a user out after several wrong passwords, so the app
then waits for you to press **Export now** or enter the login again.

## How the file is replaced

The last good export stays until the new one is complete on the server.

| Step | Request |
| :-- | :-- |
| Look for the folder and the app's own three names, one by one | `PROPFIND`, `Depth: 0` |
| Upload under `….zip.part`, then compare the size | `PUT`, `PROPFIND` |
| Move the last export to `….zip.old` | `MOVE`, `Overwrite: F` |
| Move the new one to its name | `MOVE`, `Overwrite: F` |
| Delete `….zip.old` | `DELETE` |

If the app or the connection stops halfway, the next export puts it right. If
you find only a `.old` file, it is your last good export: rename it to end in
`.zip`.

The app lists no folder and touches no other file. Requests carry your user name
and app password, your IP address and a `User-Agent` naming the Dart version.
The first request of the test goes without the login, so a mistyped address
does not get to see it.

Nextcloud can move each replaced file to **Deleted files**. Those count until
Nextcloud clears them, by its own rules.

## Getting your diary back

The app never reads the diary back from the server.

1. Download the `.zip` from your server to your phone.
2. Open **Settings → Export / Import App Data → Import** and pick it.
3. If you import workouts, turn the import in **Health sync** on again. It
   brings back those of the last 30 days, also ones you had deleted.

## Turning it off

Turning it off, resetting the profile and deleting the profile each remove the
address, the user name and the password from the phone. The file stays on the
server; delete it there. On iOS, deleting the app alone can leave them in the
Keychain, so turn the export off first, or revoke the app password.
