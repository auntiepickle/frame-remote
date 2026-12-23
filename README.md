# Frame Remote

An iPhone app for a digital art frame that runs EO2 Linux. It is a native app, with no web page inside.

It is at its beginning: this repository holds the project's skeleton, and there is nothing to install yet.

## Build it yourself

The Xcode project is not in the repository. [XcodeGen](https://github.com/yonaskolb/XcodeGen) writes it from `project.yml`, on a Mac
that has Xcode 27.1:

```
xcodegen generate
open FrameRemote.xcodeproj
```

GitHub can build and test the app too: `.github/workflows/ios.yml` does it, but only when it is started by hand.
How the owner sends it to TestFlight stands in [TESTFLIGHT.md](TESTFLIGHT.md).

## Limits

- The app knows a frame by its number or its name, and both are only labels. Something in another network that pretends to be your frame
  would be believed, and could get the frame's PIN and a photo that you send.
- A photo that has set out goes on for up to an hour, also after you closed the app. If your iPhone joins another network in that
  hour, whatever answers there at the frame's address could get the photo and the PIN. While the app is open it stops the photo instead.
- The frame talks without encryption. Whoever can read along in your home network can read the PIN and see the pictures.

## Licence

MIT, see [LICENSE](LICENSE).
