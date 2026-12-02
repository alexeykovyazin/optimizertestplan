set planonly on;
select count(*) from w1
 join w2 on w2.id = w1.a and w2.k2 = w1.b
 join w3 on w3.id = w2.a and w3.k2 = w1.b
 join w4 on w4.id = w3.a and w4.k2 = w2.b
 join w5 on w5.id = w4.a and w5.k2 = w3.b
 join w6 on w6.id = w5.a and w6.k2 = w4.b
 join w7 on w7.id = w6.a and w7.k2 = w5.b
 join w8 on w8.id = w7.a and w8.k2 = w6.b
 join w9 on w9.id = w8.a and w9.k2 = w7.b
 join w10 on w10.id = w9.a and w10.k2 = w8.b
 join w11 on w11.id = w10.a and w11.k2 = w9.b
 join w12 on w12.id = w11.a and w12.k2 = w10.b
 join w13 on w13.id = w12.a and w13.k2 = w11.b
 join w14 on w14.id = w13.a and w14.k2 = w12.b
 join w15 on w15.id = w14.a and w15.k2 = w13.b
 join w16 on w16.id = w15.a and w16.k2 = w14.b
 join w17 on w17.id = w16.a and w17.k2 = w15.b
 join w18 on w18.id = w17.a and w18.k2 = w16.b
 join w19 on w19.id = w18.a and w19.k2 = w17.b
 join w20 on w20.id = w19.a and w20.k2 = w18.b
 join w21 on w21.id = w20.a and w21.k2 = w19.b
 join w22 on w22.id = w21.a and w22.k2 = w20.b
 join w23 on w23.id = w22.a and w23.k2 = w21.b
 join w24 on w24.id = w23.a and w24.k2 = w22.b
 where w1.b = w6.b and w4.b = w9.b and w7.b = w12.b and w10.b = w15.b and w13.b = w18.b and w16.b = w21.b;
