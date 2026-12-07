"""MobileViT (Mehta & Rastegari, 2021) in TensorFlow / tf.keras, plus the
DocIntel fusion head that combines it with Apple Vision OCR features.

Written so the graph converts to a Core ML *neural network* (.mlmodel):
  * only static shapes,
  * no tensor above rank 5 (the unfold/fold below is done in rank-5 steps),
  * attention built from Dense + batched matmul (no einsum / MultiHeadAttention).
"""
import tensorflow as tf
from tensorflow.keras import layers

# Channel / transformer sizes from the paper (Table 4 / Appendix).
VARIANTS = {
    "xxs": dict(channels=[16, 16, 24, 48, 64, 80], dims=[64, 80, 96], expansion=2, final=320),
    "xs": dict(channels=[16, 32, 48, 64, 80, 96], dims=[96, 120, 144], expansion=4, final=384),
    "s": dict(channels=[16, 32, 64, 96, 128, 160], dims=[144, 192, 240], expansion=4, final=640),
}
TRANSFORMER_DEPTHS = [2, 4, 3]
NUM_HEADS = 4
PATCH = 2


def conv_bn_act(x, filters, kernel=3, strides=1, act=True, name=None):
    x = layers.Conv2D(filters, kernel, strides=strides, padding="same", use_bias=False,
                      name=None if name is None else name + "_conv")(x)
    x = layers.BatchNormalization(momentum=0.9, epsilon=1e-5,
                                  name=None if name is None else name + "_bn")(x)
    if act:
        x = layers.Activation("swish", name=None if name is None else name + "_act")(x)
    return x


def inverted_residual(x, out_channels, strides, expansion, name):
    """MobileNetV2 block (MV2)."""
    in_channels = x.shape[-1]
    h = conv_bn_act(x, in_channels * expansion, kernel=1, name=name + "_expand")
    h = layers.DepthwiseConv2D(3, strides=strides, padding="same", use_bias=False, name=name + "_dw")(h)
    h = layers.BatchNormalization(momentum=0.9, epsilon=1e-5, name=name + "_dw_bn")(h)
    h = layers.Activation("swish", name=name + "_dw_act")(h)
    h = conv_bn_act(h, out_channels, kernel=1, act=False, name=name + "_project")
    if strides == 1 and in_channels == out_channels:
        h = layers.Add(name=name + "_add")([x, h])
    return h


class ScaledDotProductAttention(layers.Layer):
    """softmax(q k^T / sqrt(d)) v on rank-4 tensors (B, groups, N, head_dim)."""

    def __init__(self, head_dim, dropout=0.0, **kwargs):
        super().__init__(**kwargs)
        self.head_dim = head_dim
        self.dropout = dropout
        self.drop = layers.Dropout(dropout)

    def call(self, inputs, training=None):
        q, k, v = inputs
        scores = tf.matmul(q, k, transpose_b=True) * (1.0 / float(self.head_dim) ** 0.5)
        weights = tf.nn.softmax(scores, axis=-1)
        weights = self.drop(weights, training=training)
        return tf.matmul(weights, v)

    def get_config(self):
        cfg = super().get_config()
        cfg.update(head_dim=self.head_dim, dropout=self.dropout)
        return cfg


def multi_head_attention(x, dim, heads, name, dropout=0.0):
    """x: (B, P, N, dim) -> (B, P, N, dim). Heads are folded into the P axis so
    the matmuls stay rank-4."""
    P, N = x.shape[1], x.shape[2]
    hd = dim // heads

    def split(t, tag):
        t = layers.Reshape((P, N, heads, hd), name=f"{name}_{tag}_split")(t)       # (B,P,N,h,hd)
        t = layers.Permute((1, 3, 2, 4), name=f"{name}_{tag}_perm")(t)             # (B,P,h,N,hd)
        return layers.Reshape((P * heads, N, hd), name=f"{name}_{tag}_merge")(t)   # (B,P*h,N,hd)

    q = split(layers.Dense(dim, name=name + "_q")(x), "q")
    k = split(layers.Dense(dim, name=name + "_k")(x), "k")
    v = split(layers.Dense(dim, name=name + "_v")(x), "v")
    o = ScaledDotProductAttention(hd, dropout, name=name + "_sdpa")([q, k, v])     # (B,P*h,N,hd)
    o = layers.Reshape((P, heads, N, hd), name=name + "_o_split")(o)
    o = layers.Permute((1, 3, 2, 4), name=name + "_o_perm")(o)                     # (B,P,N,h,hd)
    o = layers.Reshape((P, N, dim), name=name + "_o_merge")(o)
    return layers.Dense(dim, name=name + "_proj")(o)


def transformer_block(x, dim, heads, name, dropout=0.1):
    h = layers.LayerNormalization(epsilon=1e-5, name=name + "_ln1")(x)
    h = multi_head_attention(h, dim, heads, name=name + "_mha")
    h = layers.Dropout(dropout, name=name + "_drop1")(h)
    x = layers.Add(name=name + "_res1")([x, h])

    h = layers.LayerNormalization(epsilon=1e-5, name=name + "_ln2")(x)
    h = layers.Dense(dim * 2, name=name + "_ffn1")(h)
    h = layers.Activation("swish", name=name + "_ffn_act")(h)
    h = layers.Dropout(dropout, name=name + "_drop2")(h)
    h = layers.Dense(dim, name=name + "_ffn2")(h)
    h = layers.Dropout(dropout, name=name + "_drop3")(h)
    return layers.Add(name=name + "_res2")([x, h])


def unfold(x, p, name):
    """(B, H, W, d) -> (B, p*p, N, d) with N = (H/p)*(W/p). Rank <= 5 throughout."""
    H, W, d = x.shape[1], x.shape[2], x.shape[3]
    Hp, Wp = H // p, W // p
    x = layers.Reshape((Hp, p, W, d), name=name + "_r1")(x)          # (B,Hp,ph,W,d)
    x = layers.Permute((2, 1, 3, 4), name=name + "_t1")(x)           # (B,ph,Hp,W,d)
    x = layers.Reshape((p, Hp * Wp, p, d), name=name + "_r2")(x)     # (B,ph,N,pw,d)
    x = layers.Permute((1, 3, 2, 4), name=name + "_t2")(x)           # (B,ph,pw,N,d)
    return layers.Reshape((p * p, Hp * Wp, d), name=name + "_r3")(x)


def fold(x, H, W, p, name):
    """Inverse of unfold: (B, p*p, N, d) -> (B, H, W, d)."""
    d = x.shape[-1]
    Hp, Wp = H // p, W // p
    x = layers.Reshape((p, p, Hp * Wp, d), name=name + "_r1")(x)     # (B,ph,pw,N,d)
    x = layers.Permute((1, 3, 2, 4), name=name + "_t1")(x)           # (B,ph,N,pw,d)
    x = layers.Reshape((p, Hp, W, d), name=name + "_r2")(x)          # (B,ph,Hp,W,d)
    x = layers.Permute((2, 1, 3, 4), name=name + "_t2")(x)           # (B,Hp,ph,W,d)
    return layers.Reshape((H, W, d), name=name + "_r3")(x)


def mobilevit_block(x, dim, depth, name, patch=PATCH, heads=NUM_HEADS):
    in_channels = x.shape[-1]
    H, W = x.shape[1], x.shape[2]
    assert H % patch == 0 and W % patch == 0, "feature map must be divisible by the patch size"

    # Local representation.
    local = conv_bn_act(x, in_channels, kernel=3, name=name + "_local3x3")
    local = layers.Conv2D(dim, 1, use_bias=False, name=name + "_local1x1")(local)

    # Global representation: transformers over unfolded patches.
    g = unfold(local, patch, name + "_unfold")
    for i in range(depth):
        g = transformer_block(g, dim, heads, name=f"{name}_tr{i}")
    g = layers.LayerNormalization(epsilon=1e-5, name=name + "_ln")(g)
    g = fold(g, H, W, patch, name + "_fold")

    # Fusion.
    g = conv_bn_act(g, in_channels, kernel=1, name=name + "_proj")
    g = layers.Concatenate(name=name + "_concat")([x, g])
    return conv_bn_act(g, in_channels, kernel=3, name=name + "_fuse")


def mobilevit_backbone(image, variant="xxs"):
    """Returns the final (B, H/32, W/32, C) feature map."""
    cfg = VARIANTS[variant]
    c, dims, e = cfg["channels"], cfg["dims"], cfg["expansion"]

    x = conv_bn_act(image, c[0], kernel=3, strides=2, name="stem")
    x = inverted_residual(x, c[1], 1, e, "l1_mv2")
    x = inverted_residual(x, c[2], 2, e, "l2_mv2a")
    x = inverted_residual(x, c[2], 1, e, "l2_mv2b")
    x = inverted_residual(x, c[2], 1, e, "l2_mv2c")
    x = inverted_residual(x, c[3], 2, e, "l3_mv2")
    x = mobilevit_block(x, dims[0], TRANSFORMER_DEPTHS[0], "l3_mvit")
    x = inverted_residual(x, c[4], 2, e, "l4_mv2")
    x = mobilevit_block(x, dims[1], TRANSFORMER_DEPTHS[1], "l4_mvit")
    x = inverted_residual(x, c[5], 2, e, "l5_mv2")
    x = mobilevit_block(x, dims[2], TRANSFORMER_DEPTHS[2], "l5_mvit")
    return conv_bn_act(x, cfg["final"], kernel=1, name="final_1x1")


def build_docintel_model(num_classes, feature_count, image_size=256, variant="xxs", dropout=0.2):
    """Two inputs, matching the Swift app:
         image         (H, W, 3) float in [0, 1]  -- letterboxed page from FeatureEncoder.modelImage
         ocr_features  (feature_count,)            -- FeatureEncoder.encode (Apple Vision OCR)
       One output: class probabilities (softmax).
    """
    if image_size % 32 != 0:
        raise ValueError("image_size must be a multiple of 32")
    image = layers.Input((image_size, image_size, 3), name="image")
    features = layers.Input((feature_count,), name="ocr_features")

    v = mobilevit_backbone(image, variant)
    v = layers.GlobalAveragePooling2D(name="gap")(v)
    v = layers.Dropout(dropout, name="visual_drop")(v)

    t = layers.Dense(256, name="ocr_fc1")(features)
    t = layers.Activation("swish", name="ocr_act1")(t)
    t = layers.Dropout(dropout, name="ocr_drop")(t)
    t = layers.Dense(128, name="ocr_fc2")(t)
    t = layers.Activation("swish", name="ocr_act2")(t)

    z = layers.Concatenate(name="fusion")([v, t])
    z = layers.Dense(256, name="fusion_fc")(z)
    z = layers.Activation("swish", name="fusion_act")(z)
    z = layers.Dropout(dropout, name="fusion_drop")(z)
    out = layers.Dense(num_classes, activation="softmax", name="class_probs")(z)
    return tf.keras.Model([image, features], out, name=f"docintel_mobilevit_{variant}")
