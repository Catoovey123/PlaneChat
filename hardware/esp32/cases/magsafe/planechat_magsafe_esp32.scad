// PlaneChat magnetic-ring ESP32 case — parametric, mm. Print shell + lid.
// Single merged design: ring pocket for magnetic attachment only (no
// wireless charging); power/charging is USB-C, with a LiPo battery bay,
// charger bay and switch slot built in.
// part = "shell" | "lid" | "all" | "exploded"
part = "all";
board_w = 28; board_l = 55; board_t = 1.6;      // typical ESP32 DevKit; boards differ!
board_clear = 1.2; cavity_depth = 17.5;  // fits board + battery/charger bays
outer_w = 76; outer_l = 98; corner_r = 12; wall = 2.4; floor_t = 2.0;
lid_t = 2.2;
// Dedicated magnetic ring spot (phone face, -Z): standard accessory ring
magsafe_ring_d = 56;          // ring outer diameter (standard ~56mm)
magsafe_ring_id = 46;         // ring inner diameter (typical 45-47mm)
magsafe_ring_t = 1.2;         // ring thickness (typical 0.8-1.5mm)
ring_pocket_clear = 0.6;      // diametral clearance for glue/fit
ring_pocket_depth = 1.5;      // recess depth; ring sits ~0.3mm proud for contact
ring_pad_t = 2.0;             // raised phone-face pad the pocket is cut into
glue_channels = 8; glue_channel_w = 1.6; glue_channel_d = 0.5;
retention_lips = 4;           // small lips over ring outer edge (flex/snap + glue)
align_slot_l = 14; align_slot_w = 5; align_slot_depth = 1.5; // alignment magnet slot below ring
usb_w = 10; usb_h = 4.5; vent_slots = 6;
battery_w = 30; battery_l = 62; battery_t = 8;   // max LiPo cell, measure yours
charger_bay_w = 18; charger_bay_l = 24;          // TP4056 / IP5306 class board
switch_slot_l = 14;                              // slide-switch slot, right wall
antenna_bump = true; antenna_channel_w = 10;     // external antenna / PCB keep-out
lanyard = true; $fn = 72;
module rrect(w,l,r,h) hull() for(x=[-w/2+r,w/2-r],y=[-l/2+r,l/2-r]) translate([x,y,0]) cylinder(r=r,h=h);
module shell() difference() {
  rrect(outer_w,outer_l,corner_r,floor_t+cavity_depth);
  translate([0,2,floor_t]) rrect(outer_w-2*wall,outer_l-2*wall,corner_r-wall,cavity_depth+1);
  // USB-C cutouts, bottom edge: ESP32 (centre) + charger board (right,
  // for charging the battery / running from USB-C power)
  translate([-usb_w/2,-outer_l/2-1,floor_t+1.2]) cube([usb_w,wall+2,usb_h]);
  translate([25-usb_w/2-1,-outer_l/2-1,floor_t+1.2]) cube([usb_w+2,wall+2,usb_h]);
  // slide-switch slot, right wall
  translate([outer_w/2-wall-1,-8,floor_t+4]) cube([wall+2,switch_slot_l,5]);
  // LED window + boot/reset pinholes in floor-side wall
  translate([outer_w/2-wall-1,-18,floor_t+3]) rotate([0,90,0]) cylinder(d=3,h=wall+2);
  translate([outer_w/2-wall-1,-26,floor_t+3]) rotate([0,90,0]) cylinder(d=1.8,h=wall+2);
  // Dedicated recessed magnetic ring pocket in raised pad (see magsafe_pad)
  translate([0,6,-ring_pad_t-0.1]) difference(){
    cylinder(d=magsafe_ring_d+ring_pocket_clear,h=ring_pocket_depth+0.1);
    cylinder(d=magsafe_ring_id-ring_pocket_clear,h=ring_pocket_depth+0.3); }
  // radial glue channels in pocket floor (squeeze-out / adhesion)
  for(i=[0:glue_channels-1]) rotate([0,0,i*360/glue_channels])
    translate([magsafe_ring_id/2-1,6-glue_channel_w/2,-ring_pad_t+ring_pocket_depth-glue_channel_d])
      cube([(magsafe_ring_d-magsafe_ring_id)/2+2,glue_channel_w,glue_channel_d+0.1]);
  // alignment magnet slot below ring (vertical capsule)
  translate([0,6-magsafe_ring_d/2-6,-ring_pad_t-0.1]) hull(){
    translate([0,align_slot_l/2-align_slot_w/2,0]) cylinder(d=align_slot_w+ring_pocket_clear,h=align_slot_depth+0.1);
    translate([0,-align_slot_l/2+align_slot_w/2,0]) cylinder(d=align_slot_w+ring_pocket_clear,h=align_slot_depth+0.1); }
}
module magsafe_pad() { // raised pad + retention lips around ring pocket
  translate([0,6,-ring_pad_t]) difference(){
    cylinder(d=magsafe_ring_d+7,h=ring_pad_t);
    translate([0,0,-0.1]) difference(){
      cylinder(d=magsafe_ring_d+ring_pocket_clear,h=ring_pocket_depth+0.1);
      cylinder(d=magsafe_ring_id-ring_pocket_clear,h=ring_pocket_depth+0.3); } }
  // centre disc inside ring (phone-face contact, keeps pocket recessed)
  translate([0,6,-ring_pad_t+ring_pocket_depth-0.4]) cylinder(d=magsafe_ring_id-ring_pocket_clear,h=0.4);
  for(i=[0:retention_lips-1]) rotate([0,0,45+i*360/retention_lips])
    translate([magsafe_ring_d/2-1.2,6-2.5,-ring_pad_t]) cube([3.2,5,0.7]); // lip over ring edge
  // alignment slot surround
  translate([0,6-magsafe_ring_d/2-6,-ring_pad_t]) hull(){
    translate([0,align_slot_l/2,0]) cylinder(d=align_slot_w+4,h=ring_pad_t);
    translate([0,-align_slot_l/2,0]) cylinder(d=align_slot_w+4,h=ring_pad_t); }
}
module rails() { // board slide rails + antenna keep-out zone at top (+Y, no metal/copper)
  for(x=[-board_w/2-1,board_w/2-1]) translate([x,-board_l/2-8,floor_t]) cube([2,board_l+4,2.2]);
  for(x=[-board_w/2,board_w/2-3]) translate([x,board_l/2-4,floor_t]) cube([3,3,4]); // stops
}
module lid() difference() {
  union() {
    rrect(outer_w,outer_l,corner_r,lid_t);
    translate([0,0,-2.6]) difference(){ rrect(outer_w-2*wall-0.6,outer_l-2*wall-0.6,corner_r-wall,2.6);
      translate([0,0,-0.1]) rrect(outer_w-2*wall-4.6,outer_l-2*wall-4.6,corner_r-wall-2,2.8); } // snap lip
    if(antenna_bump) translate([0,outer_l/2-16,lid_t]) rotate([0,90,0])
      cylinder(d=antenna_channel_w,h=34,center=true); // antenna housing bump/channel across top
  }
  for(i=[0:vent_slots-1]) translate([-24+i*9.6,-22,-1]) hull(){ cylinder(d=4,h=lid_t+2);
    translate([0,26,0]) cylinder(d=4,h=lid_t+2); } // vent slots
  translate([0,outer_l/2-16,lid_t+1]) rotate([0,90,0]) cylinder(d=antenna_channel_w-3.2,h=35,center=true);
  translate([-usb_w/2,-outer_l/2-1,-3]) cube([usb_w,wall+2,3]); // lid USB notch
}
module lanyard_loop() if(lanyard) translate([outer_w/2+3,-outer_l/2+14,5]) rotate([90,0,0])
  difference(){ cylinder(d=14,h=4,center=true); cylinder(d=8,h=5,center=true); }
if(part=="shell"||part=="all"||part=="exploded"){ shell(); magsafe_pad(); rails(); lanyard_loop(); }
if(part=="lid") lid();
if(part=="all") translate([0,0,floor_t+cavity_depth]) lid();
if(part=="exploded") translate([0,0,floor_t+cavity_depth+18]) lid();

module power_bays() {  // merged USB-C + battery power (always fitted)
  translate([-34,-44,floor_t]) cube([battery_w,battery_l,1]);        // battery bay pad
  translate([-34,-44,floor_t+1]) cube([2,battery_l,5]);
  translate([-6,-44,floor_t+1]) cube([2,battery_l,5]);
  translate([-34,16,floor_t+1]) cube([battery_w,2,5]);               // bay end stop
  translate([16,-44,floor_t]) cube([charger_bay_w,charger_bay_l,2]); // charger bay
  translate([16,-22,floor_t+2]) cube([charger_bay_w,2,2]);           // charger end stop
  translate([outer_w/2-3,-8,floor_t+4]) cube([3,switch_slot_l,5]);   // switch surround
  translate([-2,-46,floor_t]) cube([4,10,1.2]);                      // wiring channel
}
if(part=="shell"||part=="all"||part=="exploded") power_bays();
