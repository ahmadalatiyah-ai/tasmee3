# The Arabic phoneme model (on trial, for du'a and ziyarat)

`zipformer_p_arabic_v2.int8.onnx` is **zipformer_p-arabic-v2** by Muno459
(huggingface.co/Muno459/zipformer_p-arabic-v2): a streaming phoneme recogniser for Arabic.

Its usage agreement: it may be used, fine-tuned and redistributed, with its outputs, only in
applications that are free to their users; it may not be sold, put behind a subscription or a
paywall, or earn revenue through advertising; and these terms pass on to whoever it is shared with.
Tasmee3 is free and has no advertising.

The model file is not kept in this repository (access to it is asked for on its page): download
`zipformer_p_arabic_v2.int8.onnx` from there into this folder. Without it the app builds and hears
du'a as before (Tilawa, or Apple's recogniser).

`model.json` describes the model to the app: its inputs, the memory it is given back with each
piece of sound, and the letter each of its 251 units begins with.
