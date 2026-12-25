# FlagCheckKit for iOS

A drop-in relationship agent for dating apps. Your members get a calm second opinion on a conversation and
three replies they can drop straight into your message box.

- Developer guide: https://lanhuhoa-ai.github.io/FlagCheck-Dating-Chat-AI/developers/
- Visual builder (design it by clicking): https://lanhuhoa-ai.github.io/FlagCheck-Dating-Chat-AI/developers/builder.html

Requires iOS 16 and Xcode 16. No third-party dependencies.

## Install

In Xcode choose **File > Add Package Dependencies** and paste:

```
https://github.com/lanhuhoa-ai/FlagCheckKit-iOS
```

Select version `1.0.0` or later and add the `FlagCheckKit` library to your app target.

## Use

```swift
import FlagCheckKit

// Once, at launch
FlagCheckAgent.configure(apiKey: "fc_live_...")

// From your chat screen
FlagCheckAgent.present(
    from: self,
    matchContext: FlagCheckMatchContext(
        matchFirstName: "Alex",
        statedIntent: "Life partner",
        recentMessages: [.match("How did the speech go?"), .me("Great! Coffee Saturday?")]
    ),
    onInsertReply: { reply in self.chatInputBar.text = reply }
)
```

You need a FlagCheck partner API key. Request one at lnh.creativestudio@gmail.com. Use of this SDK requires
a FlagCheck partner agreement.
