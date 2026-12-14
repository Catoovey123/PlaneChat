// MacBook Pro 2020 shell - SIMPLE design, mirrors generate_stl.py.
// Plain solid plate + housing with ESP32 bay + battery bay + charger bay,
// two USB-C holes (ESP32 + charging) + minimal switch slot only.
// No vents, logo window, ribs, cable tray or extra indents.
part = "all"; lid_w = 304.1; lid_d = 212.4; plate_w = 292.1; plate_d = 200.4;
plate_t = 1.4; housing_w = 256; housing_d = 64; bay_h = 18; wall = 2.4;
board_w = 27.94; board_l = 57.15; pin_row_l = 53.34; pin_spacing = 25.40; header_clear = 9.5; usb_centres = [-6.7, 6.7]; // ESP32-S3 DevKitC-1 N8R2/N16R8 44-pin dual USB-C battery_w = 92; battery_l = 50; switch_slot_l = 12;
module shell() difference() {
  union() { cube([plate_w,plate_d,plate_t],center=true);
    translate([-housing_w/2,-90,plate_t]) cube([housing_w,housing_d,bay_h]);
    translate([-66,-84,plate_t]) cube([battery_w,2,5]); } // battery bay end
  translate([-housing_w/2+wall,-90+wall,plate_t]) cube([housing_w-2*wall,housing_d-2*wall,bay_h+1]);
  translate([-103,-92,4]) cube([12,wall+2,7]); // ESP32 USB-C
  translate([62,-92,4]) cube([12,wall+2,7]);   // charger USB-C
  translate([92,-92,4]) cube([switch_slot_l,wall+2,7]); // switch slot
}
module cover() translate([-housing_w/2-1,-91,plate_t+bay_h]) cube([housing_w+2,housing_d+2,2.2]); // plain solid cover
if(part=="shell"||part=="all"||part=="exploded") shell();
if(part=="cover") cover();
if(part=="all"||part=="exploded") translate([0,0,part=="exploded"?18:0]) cover();
