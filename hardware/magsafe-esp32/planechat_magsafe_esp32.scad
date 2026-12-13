// PlaneChat MagSafe ESP32 case — parametric, mm. Print shell + lid.
// part = "shell" | "lid" | "all" | "exploded"
part = "all";
board_w = 28; board_l = 55; board_t = 1.6;      // typical ESP32 DevKit; variants vary!
board_clear = 1.2; cavity_depth = 10.5;
outer_w = 76; outer_l = 98; corner_r = 12; wall = 2.4; floor_t = 2.0;
lid_t = 2.2; magsafe_ring_d = 56; magsafe_ring_w = 4.5; // iPhone MagSafe ring ~56mm OD
usb_w = 10; usb_h = 4.5; vent_slots = 6;
antenna_bump = true; antenna_channel_w = 10;     // external antenna / PCB keep-out
lanyard = true; $fn = 72;
module rrect(w,l,r,h) hull() for(x=[-w/2+r,w/2-r],y=[-l/2+r,l/2-r]) translate([x,y,0]) cylinder(r=r,h=h);
module shell() difference() {
  rrect(outer_w,outer_l,corner_r,floor_t+cavity_depth);
  translate([0,2,floor_t]) rrect(outer_w-2*wall,outer_l-2*wall,corner_r-wall,cavity_depth+1);
  // USB-C cutout, bottom edge (board USB end down)
  translate([-usb_w/2,-outer_l/2-1,floor_t+1.2]) cube([usb_w,wall+2,usb_h]);
  // LED window + boot/reset pinholes in floor-side wall
  translate([outer_w/2-wall-1,-18,floor_t+3]) rotate([0,90,0]) cylinder(d=3,h=wall+2);
  translate([outer_w/2-wall-1,-26,floor_t+3]) rotate([0,90,0]) cylinder(d=1.8,h=wall+2);
  // MagSafe magnet-ring groove on phone face (glue in a 56mm steel/magnet ring)
  translate([0,6,-0.1]) difference(){ cylinder(d=magsafe_ring_d+1,h=1.0); cylinder(d=magsafe_ring_d-2*magsafe_ring_w,h=1.2); }
  translate([0,6-magsafe_ring_d/2-3,-0.1]) cylinder(d=6,h=1.0); // alignment magnet pocket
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
if(part=="shell"||part=="all"||part=="exploded"){ shell(); rails(); lanyard_loop(); }
if(part=="lid") lid();
if(part=="all") translate([0,0,floor_t+cavity_depth]) lid();
if(part=="exploded") translate([0,0,floor_t+cavity_depth+18]) lid();
