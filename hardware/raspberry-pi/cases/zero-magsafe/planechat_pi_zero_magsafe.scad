
// PlaneChat Pi Zero 2 W MagSafe case — parametric, mm.
// Merged single design: micro-USB PWR (mains/charging) + battery/UPS bay.
// MagSafe ring = MAGNETIC MOUNT ONLY: no Qi coil, no wireless charging.
// part = "shell" | "lid" | "all" | "exploded"
part = "all";
board_w = 30; board_l = 65; board_t = 1.6;   // Pi Zero 2 W (Zero/Zero W same outline)
board_y = 4;                                  // board centre; antenna end +Y
hole_spacing_x = 23; hole_spacing_y = 58;     // Pi Zero mounting holes, M2.5
cavity_depth = 20;                            // bay + raised board + header clearance
outer_w = 72; outer_l = 92; corner_r = 12; wall = 2.4; floor_t = 2.0; lid_t = 2.2;
magsafe_ring_d = 56; magsafe_ring_id = 46; magsafe_ring_t = 1.2;
ring_pocket_clear = 0.6; ring_pocket_depth = 1.5; ring_pad_t = 2.0; ring_cy = -4;
glue_channels = 8; retention_lips = 4;
align_slot_l = 14; align_slot_w = 5; align_slot_depth = 1.5;
port_cutout_h = 7;                            // lower-band port slots, +X edge
hdmi_y = board_y+16; usb_otg_y = board_y-4; usb_pwr_y = board_y-20; // approx: measure!
sd_slot_w = 16; vent_slots = 6;
antenna_bump = true; antenna_keepout_l = 12;  // +Y end, clear of ring metal
lanyard = true; $fn = 72;
board_shelf_h = 9;                            // board raised on bosses; bay below
battery_bay = true;                           // merged USB + battery: ONE design
cell_max_w = 28; cell_max_l = 33; cell_max_t = 7;   // pouch cell under board
charger_bay_l = 15;                           // -Y pocket: charge+boost/UPS board
switch_slot_w = 9; switch_x = 10;             // slide-switch slot, -Y end wall
module rrect(w,l,r,h) hull() for(x=[-w/2+r,w/2-r],y=[-l/2+r,l/2-r])
  translate([x,y,0]) cylinder(r=r,h=h);
module shell() difference() {
  rrect(outer_w,outer_l,corner_r,floor_t+cavity_depth);
  translate([0,0,floor_t]) rrect(outer_w-2*wall,outer_l-2*wall,corner_r-wall,cavity_depth+1);
  for(y=[hdmi_y,usb_otg_y,usb_pwr_y])  // mini-HDMI + 2x micro-USB, +X edge
    translate([outer_w/2-wall-1,y-7,floor_t+8]) cube([wall+2,14,port_cutout_h]);
  translate([-6-sd_slot_w/2,-outer_l/2-1,floor_t+8]) cube([sd_slot_w,wall+2,port_cutout_h]); // microSD
  translate([switch_x-switch_slot_w/2,-outer_l/2-1,floor_t+1])  // slide-switch slot
    cube([switch_slot_w,wall+2,6]);
  translate([-outer_w/2-1,board_y+24,floor_t+board_shelf_h+2]) rotate([0,90,0]) cylinder(d=3,h=wall+2); // LED
  // recessed MagSafe ring pocket in raised pad (-Z face)
  translate([0,ring_cy,-ring_pad_t-0.1]) difference() {
    cylinder(d=magsafe_ring_d+ring_pocket_clear,h=ring_pocket_depth+0.1);
    cylinder(d=magsafe_ring_id-ring_pocket_clear,h=ring_pocket_depth+0.3); }
  for(i=[0:glue_channels-1]) rotate([0,0,i*360/glue_channels])  // glue channels
    translate([magsafe_ring_id/2-1,ring_cy-0.8,-ring_pad_t+ring_pocket_depth-0.5])
      cube([(magsafe_ring_d-magsafe_ring_id)/2+2,1.6,0.6]);
  translate([0,ring_cy-34,-ring_pad_t-0.1]) hull() {  // alignment magnet slot
    translate([0,align_slot_l/2-align_slot_w/2,0]) cylinder(d=align_slot_w+ring_pocket_clear,h=align_slot_depth+0.1);
    translate([0,-align_slot_l/2+align_slot_w/2,0]) cylinder(d=align_slot_w+ring_pocket_clear,h=align_slot_depth+0.1); }
}
module magsafe_pad() {
  translate([0,ring_cy,-ring_pad_t]) difference() {
    cylinder(d=magsafe_ring_d+7,h=ring_pad_t);
    translate([0,0,-0.1]) difference() {
      cylinder(d=magsafe_ring_d+ring_pocket_clear,h=ring_pocket_depth+0.1);
      cylinder(d=magsafe_ring_id-ring_pocket_clear,h=ring_pocket_depth+0.3); } }
  translate([0,ring_cy,-ring_pad_t+ring_pocket_depth-0.4])
    cylinder(d=magsafe_ring_id-ring_pocket_clear,h=0.4);
  for(i=[0:retention_lips-1]) rotate([0,0,45+i*360/retention_lips])
    translate([magsafe_ring_d/2-1.2,ring_cy-2.5,-ring_pad_t]) cube([3.2,5,0.7]);
  translate([0,ring_cy-34,-ring_pad_t]) hull() {
    translate([0,align_slot_l/2,0]) cylinder(d=align_slot_w+4,h=ring_pad_t);
    translate([0,-align_slot_l/2,0]) cylinder(d=align_slot_w+4,h=ring_pad_t); }
}
module bosses() for(x=[-hole_spacing_x/2,hole_spacing_x/2])
  for(y=[board_y-hole_spacing_y/2,board_y+hole_spacing_y/2])
    translate([x,y,floor_t]) difference() {   // tall bosses = board shelf over bay
      cylinder(d=6.4,h=board_shelf_h); translate([0,0,-0.1]) cylinder(d=2.8,h=board_shelf_h+0.2); }
module battery_bay_walls() if (battery_bay) {
  for(x=[-17,15]) translate([x,board_y-34,floor_t]) cube([2,56,board_shelf_h+2.2]);
  translate([-15,board_y-34,floor_t]) cube([30,2,7]);          // charger end stop
  translate([-15,board_y+20,floor_t]) cube([30,2,board_shelf_h]); // antenna edge stop
  for(x=[-15,5]) translate([x,board_y-17,floor_t]) cube([10,2,5]); // divider stubs
  for(x=[4,14]) translate([x,-outer_l/2+wall,floor_t])        // switch pocket rails
    cube([2,(board_y-34)-(-outer_l/2+wall),6]);
}
module lid() difference() {
  union() {
    rrect(outer_w,outer_l,corner_r,lid_t);
    translate([0,0,-2.6]) difference() {  // snap lip
      rrect(outer_w-2*wall-0.6,outer_l-2*wall-0.6,corner_r-wall,2.6);
      translate([0,0,-0.1]) rrect(outer_w-2*wall-4.6,outer_l-2*wall-4.6,corner_r-wall-2,2.8); }
    if (antenna_bump) translate([0,outer_l/2-13,lid_t]) rotate([0,90,0])
      cylinder(d=10,h=34,center=true);
  }
  for(i=[0:vent_slots-1]) translate([-27+i*10.8,-30,-1]) hull() {  // vent slots
    cylinder(d=4,h=lid_t+2); translate([0,52,0]) cylinder(d=4,h=lid_t+2); }
  translate([0,outer_l/2-13,lid_t+1]) rotate([0,90,0]) cylinder(d=6.8,h=35,center=true);
}
module lanyard_loop() if (lanyard)
  translate([outer_w/2+3,-outer_l/2+14,5]) rotate([90,0,0])
    difference(){ cylinder(d=14,h=4,center=true); cylinder(d=8,h=5,center=true); }
if (part=="shell"||part=="all"||part=="exploded") { shell(); magsafe_pad(); bosses(); battery_bay_walls(); lanyard_loop(); }
if (part=="lid") lid();
if (part=="all") translate([0,0,floor_t+cavity_depth]) lid();
if (part=="exploded") translate([0,0,floor_t+cavity_depth+18]) lid();
