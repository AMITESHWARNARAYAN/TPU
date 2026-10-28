import pya
import sys

gds_file = "/home/amit/asic/experiments/tpu/tpu_v4/openlane/tpu_v4_exact/runs/run_tpu_v4/final/gds/tpu_v4_core.gds"
lyp_file = "/home/amit/.volare/sky130A/libs.tech/klayout/tech/sky130A.lyp"
out_png  = "/home/amit/asic/experiments/tpu/tpu_v4/tpu_v4_layout.png"

try:
    layout_view = pya.LayoutView()
    layout_view.load_layout(gds_file)
    layout_view.load_layer_props(lyp_file)
    layout_view.max_hier()
    layout_view.save_image(out_png, 1920, 1920)
    print(f"Successfully generated layout image: {out_png}")
except Exception as e:
    print(f"Error: {e}")

