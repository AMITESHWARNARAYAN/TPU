import pya

gds_file = "/home/amit/asic/experiments/tpu/tpu_v4/openlane/tpu_v4_exact/final/gds/tpu_v4_core.gds"
lyp_file = "/home/amit/.volare/sky130A/libs.tech/klayout/tech/sky130A.lyp"

def render(out_png, title, show_layers):
    lv = pya.LayoutView()
    lv.load_layout(gds_file)
    lv.load_layer_props(lyp_file)
    
    # Hide all or filter
    if show_layers is not None:
        for node in lv.each_layer():
            name = node.name.lower()
            source = node.source.lower()
            visible = any(l.lower() in name or l.lower() in source for l in show_layers)
            node.visible = visible
            
    lv.max_hier()
    lv.zoom_fit()
    lv.save_image(out_png, 1600, 1600)
    print(f"Rendered {title} -> {out_png}")

# Full chip
render("/home/amit/asic/experiments/tpu/tpu_v4/docs/images/tpu_v4_full_layout.png", "Full Chip", None)

# Power grid only (met4, met5)
render("/home/amit/asic/experiments/tpu/tpu_v4/docs/images/tpu_v4_power_grid.png", "Power Grid (Met4, Met5)", ["met4", "met5"])

# Routing only (met1, met2, met3)
render("/home/amit/asic/experiments/tpu/tpu_v4/docs/images/tpu_v4_routing.png", "Signal Routing (Met1..Met3)", ["met1", "met2", "met3"])

