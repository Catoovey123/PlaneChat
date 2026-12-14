
// PlaneChat Pi 4 / Pi 5 desktop (PC-style) case — parametric, mm.
// Merged design: USB-C mains + optional battery/UPS bay under raised board.
// part = "shell" | "lid" | "all" | "exploded"
part = "all";
board_w = 85; board_l = 56; board_t = 1.6;    // Pi 4 / Pi 5 outline (approx.)
hole_spacing_x = 58; hole_spacing_y = 49;     // mounting holes, M2.5
hole_x0 = -39;                                // first hole column (asymmetric!)
cavity_depth = 38;                            // bay + raised board + heatsink/HAT room
board_shelf_h = 12;                           // board raised on bosses; bay below
battery_bay = true;                           // merged USB-C + battery: ONE design
cell_max_w = 48; cell_max_l = 58; cell_max_t = 9;   // pouch cell under board
charger_bay_l = 13;                           // -X pocket: UPS/charge board
switch_slot_w = 8; switch_y = 18;             // slide-switch slot, -X wall
outer_w = 104; outer_l = 74; corner_r = 6; wall = 2.8; floor_t = 2.5; lid_t = 2.4;
port_band_h = 17; vent_band_h = 8;            // port band (raised board) + vent band
battery_band_h = 11;                          // lower band: bay + switch slot
usb_eth_w = 52;                               // +X edge: 2x USB-A stack + Ethernet
usb_c_x = -30; hdmi_x = -8; audio_x = 16;     // -Y front edge (approx: Pi4 vs Pi5 differ)
sd_slot_w = 18;                               // -X edge microSD access
fan_size = 40; fan_hole_spacing = 32; fan_cx = 8; fan_cy = 0; // lid fan mount
vent_slots = 8; feet = true; feet_h = 3;
lid_screws = 4;                               // M3 into corner posts (snap lip too)
antenna_keepout_l = 14;                       // Wi-Fi/BLE antenna: board -X/+Y corner zone
$fn = 64;
module rrect(w,l,r,h) hull() for(x=[-w/2+r,w/2-r],y=[-l/2+r,l/2-r])
  translate([x,y,0]) cylinder(r=r,h=h);
module shell() difference() {
  rrect(outer_w,outer_l,corner_r,floor_t+cavity_depth);
  translate([0,0,floor_t]) rrect(outer_w-2*wall,outer_l-2*wall,corner_r-wall,cavity_depth+1);
  translate([outer_w/2-wall-1,-usb_eth_w/2,floor_t+battery_band_h]) cube([wall+2,usb_eth_w,port_band_h]);
  translate([usb_c_x-9,-outer_l/2-1,floor_t+battery_band_h]) cube([18,wall+2,port_band_h]); // USB-C mains
  translate([hdmi_x-13,-outer_l/2-1,floor_t+battery_band_h]) cube([26,wall+2,port_band_h]); // HDMI x2
  translate([audio_x-8,-outer_l/2-1,floor_t+battery_band_h]) cube([16,wall+2,port_band_h]); // audio/spare
  translate([-outer_w/2-1,-14-sd_slot_w/2,floor_t+battery_band_h]) cube([wall+2,sd_slot_w,10]); // microSD
  translate([-outer_w/2-1,switch_y-switch_slot_w/2,floor_t+2])  // slide-switch slot
    cube([wall+2,switch_slot_w,6]);
  for(y=[-24,-12,0,12,24])  // side vent slots, vent band
    translate([-outer_w/2-1,y-3,floor_t+battery_band_h+port_band_h]) cube([wall+2,6,vent_band_h]);
  for(x=[-36,-24,-12,0,12,24,36])
    translate([x-3,outer_l/2-wall-1,floor_t+battery_band_h+port_band_h]) cube([6,wall+2,vent_band_h]);
  // front LED window + Pi 5 power-button pinhole (front-right of -Y edge)
  translate([34,-outer_l/2-1,floor_t+battery_band_h+6]) rotate([90,0,0]) cylinder(d=3,h=wall+2);
  translate([42,-outer_l/2-1,floor_t+battery_band_h+6]) rotate([90,0,0]) cylinder(d=2,h=wall+2);
}
module bosses() {
  for(x=[hole_x0,hole_x0+hole_spacing_x]) for(y=[-hole_spacing_y/2,hole_spacing_y/2])
    translate([x,y,floor_t]) difference() {   // tall bosses = board shelf over bay
      cylinder(d=7.2,h=board_shelf_h); translate([0,0,-0.1]) cylinder(d=2.8,h=board_shelf_h+0.2); }
  for(x=[-outer_w/2+7,outer_w/2-7]) for(y=[-outer_l/2+7,outer_l/2-7])  // lid posts
    translate([x,y,floor_t]) difference() {
      cylinder(d=8.4,h=cavity_depth-2); translate([0,0,-0.1]) cylinder(d=3,h=cavity_depth); }
}
module battery_bay_walls() if (battery_bay) {
  for(y=[-27,25]) translate([-40,y,floor_t]) cube([78,2,10]);  // bay side walls
  translate([36,-25,floor_t]) cube([2,50,10]);                 // +X end stop
  translate([-40,-25,floor_t]) cube([2,50,10]);                // -X end stop
  for(y=[-25,10]) translate([-27,y,floor_t]) cube([2,15,6]);   // divider stubs
  for(y=[13,23]) translate([-outer_w/2+wall,y,floor_t]) cube([6,2,7]); // switch rails
  translate([-44,30,floor_t]) cube([88,2,18]);                 // GPIO cable guide wall
}
module feet_pads() if (feet) for(x=[-outer_w/2+12,outer_w/2-12])
  for(y=[-outer_l/2+12,outer_l/2-12]) translate([x,y,-feet_h]) cylinder(d=12,h=feet_h);
module lid() difference() {
  union() {
    rrect(outer_w,outer_l,corner_r,lid_t);
    translate([0,0,-2.6]) difference() {  // snap lip (screws are primary fixing)
      rrect(outer_w-2*wall-0.6,outer_l-2*wall-0.6,corner_r-wall,2.6);
      translate([0,0,-0.1]) rrect(outer_w-2*wall-4.6,outer_l-2*wall-4.6,corner_r-wall-2,2.8); }
    translate([fan_cx,fan_cy,lid_t]) difference() {  // 40mm fan mount ring
      cylinder(d=46,h=3); translate([0,0,-0.1]) cylinder(d=39,h=3.2); }
    for(dx=[-fan_hole_spacing/2,fan_hole_spacing/2])
      for(dy=[-fan_hole_spacing/2,fan_hole_spacing/2])
        translate([fan_cx+dx,fan_cy+dy,lid_t]) cylinder(d=6,h=3);
  }
  for(i=[0:vent_slots-1]) translate([-44+i*11,-28,-1]) hull() {  // lid vent slots
    cylinder(d=4.5,h=lid_t+2); translate([0,48,0]) cylinder(d=4.5,h=lid_t+2); }
  translate([fan_cx,fan_cy,-1]) cylinder(d=38,h=lid_t+5);       // fan aperture
  for(dx=[-fan_hole_spacing/2,fan_hole_spacing/2])
    for(dy=[-fan_hole_spacing/2,fan_hole_spacing/2])
      translate([fan_cx+dx,fan_cy+dy,-1]) cylinder(d=2.8,h=lid_t+5); // fan screws
  for(x=[-outer_w/2+7,outer_w/2-7]) for(y=[-outer_l/2+7,outer_l/2-7])
    translate([x,y,-1]) cylinder(d=3.2,h=lid_t+2);               // lid screw holes
}
if (part=="shell"||part=="all"||part=="exploded") { shell(); bosses(); battery_bay_walls(); feet_pads(); }
if (part=="lid") lid();
if (part=="all") translate([0,0,floor_t+cavity_depth]) lid();
if (part=="exploded") translate([0,0,floor_t+cavity_depth+22]) lid();
