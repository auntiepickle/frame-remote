# The app on your iPhone, through TestFlight

These steps only the owner of the Apple account and of this repository can do. Steps 1 to 6 are for once, 7 to 9 for each new version.

Never write the key, or any of the values from steps 4 and 5, into a file here, an issue or a message.

1. **Register the app group.** It is the place on the iPhone that the app will share with its share extension. On
   <https://developer.apple.com/account>, open *Certificates, Identifiers & Profiles*, then *Identifiers*, and press **+**. Choose
   *App Groups*. Description: `Frame Remote`. Identifier: `group.io.github.auntiepickle.frameremote`. Then *Continue* and *Register*.

2. **Register the app's identifier.** On the same page press **+** again. Choose *App IDs*, then *App*. Description: `Frame Remote`.
   Choose *Explicit* and enter `io.github.auntiepickle.frameremote`. In the list below tick *App Groups* and nothing more, then
   *Continue* and *Register*. Now open the new identifier in the list, press *Configure* (or *Edit*) next to *App Groups*, tick the
   group from step 1, and confirm until the page is done. Without this the upload stops.

3. **Make the app's record.** On <https://appstoreconnect.apple.com>, open *Apps*, press **+** and choose *New App*. Platform: iOS. As
   the bundle ID choose the one from step 2. If the name `Frame Remote` is taken in the App Store, any other will do: it is not the
   name under the icon. The SKU is a label for you alone, for instance `frameremote`. If the page does not let you add an app, look
   under *Business* for an agreement that waits for your yes.

4. **Choose a key.** With it GitHub may sign and send the app for you. You decide: use a key that you have, if you still have its file
   and it is a *team key* with the role *Admin*, or make one for this app alone, which you can later revoke without breaking anything
   else. To make one, open *Users and Access* in App Store Connect, then *Integrations*, *App Store Connect API*, *Team Keys*, and
   press **+** or *Generate API Key*. (The very first time, the page asks you to request access.)
   - Role: **Admin**. Apple gives the permission to sign in its cloud to the Account Holder and to Admins. App Managers and Developers
     can get it as an extra, but Apple describes that for people. Its pages do not say whether a key can have it.
   - Such a key works for *all* your apps, and Apple cannot limit it to one. That is why it lies behind your approval.
   - Download the file (`AuthKey_….p8`) and keep it in a safe place. Apple offers it only once.
   - Note the *Key ID* in the key's row, and the *Issuer ID* near the top of the page.

5. **Make the place for the key on GitHub.** The repository must be public: with GitHub's Free, Pro and Team plans a required approval
   exists only there. Open *Settings*, *Environments*, *New environment*, and call it `testflight`.
   - Tick *Required reviewers*, enter yourself and nobody else, and leave *Prevent self-review* off.
   - Take the tick away from *Allow administrators to bypass configured protection rules*.
   - Press *Save protection rules*.
   - Under *Deployment branches and tags* choose *Selected branches and tags* and add `main`.
   - Under *Environment secrets* (not the repository's secrets) add these four:

   | Name | Value |
   |---|---|
   | `ASC_KEY` | the whole text of the `.p8` file, with its first and its last line |
   | `ASC_KEY_ID` | the Key ID |
   | `ASC_ISSUER_ID` | the Issuer ID |
   | `APPLE_TEAM_ID` | the Team ID, ten characters, under *Membership details* on <https://developer.apple.com/account> |

6. **Try the key.** Open *Actions*, *TestFlight*, *Run workflow*, choose `only check the secrets`, start it, and approve it as in
   step 8. It builds and sends nothing. If something is missing or wrong, it says what, in plain words. Two things it does
   not look at: whether the key's role is enough for signing, and the app group. They show at the first upload.

7. **Start an upload.** *Actions*, *TestFlight*, *Run workflow*, `upload`. The app is built first. As long as it has no icon, the run
   stops at once and says so.

8. **Approve it.** When the app is built, GitHub asks for you: open the run, press *Review deployments*, tick `testflight`, press *Approve
   and deploy*. Until then nothing is signed or sent. You have 30 days. If this last part fails, repair what it names and choose
   *Re-run failed jobs*. It asks for your approval again, but does not build again.

9. **Get it onto the iPhone.** Apple first processes the build and writes you an e-mail when that is done. Its pages do not say how
   long it takes. The first time only: open the app in App Store Connect, *TestFlight*, press **+** next to *Internal Testing*, make a
   group with *Enable automatic distribution*, and invite yourself to it. Install Apple's app *TestFlight* on the iPhone and accept
   the invitation there. Later builds should then appear by themselves. If one does not, add it to the group by hand. A build can be
   used for 90 days.

## Later, when the app gets its share extension

Before the first upload with the extension, register a second identifier as in step 2, with the same app group from step 1:
`io.github.auntiepickle.frameremote.share`. Apple's pages do not say whether the key could do this, or steps 1 and 2, by itself, so do
it by hand.
