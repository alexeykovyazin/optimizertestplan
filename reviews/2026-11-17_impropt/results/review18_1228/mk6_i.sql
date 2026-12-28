create database 'D:/claude_work/beta2027r2/r18/r6_i.fdb' page_size 16384 default character set utf8;
create table ra (id int not null primary key, g int, w int);
create table rb (id int not null primary key, k int, v int);
create table rc (id int not null primary key, k int, v int);
commit;
set term ^;
execute block as declare i int = 1; begin
 while (i <= 400) do begin insert into ra values (:i, iif(mod(:i,31)=0, null, mod(:i,9)), mod(:i*7,40)); i = i + 1; end
 i = 1; while (i <= 2000) do begin insert into rb values (:i, iif(mod(:i,53)=0, null, mod(:i*13,370)+1), iif(mod(:i,17)=0,null,mod(:i,8))); i = i + 1; end
 i = 1; while (i <= 1500) do begin insert into rc values (:i, iif(mod(:i,41)=0, null, mod(:i*11,310)+1), iif(mod(:i,19)=0,null,mod(:i,10))); i = i + 1; end
end^
set term ;^
commit;
create index rb_k on rb(k); create index rc_k on rc(k); commit;
set statistics index rb_k; commit;
exit;
