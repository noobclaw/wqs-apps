package com.qunsheng.tilegrid

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.*
import kotlinx.coroutines.*

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.focus.onFocusChanged
import java.util.UUID

@Composable fun Paper(content:@Composable ColumnScope.()->Unit) {
    Surface(shape=RoundedCornerShape(18.dp),modifier=Modifier.fillMaxWidth()) {
        Column(Modifier.padding(14.dp),verticalArrangement=Arrangement.spacedBy(9.dp),content=content)
    }
}
@Composable fun Heading(title:String) { Text(title,fontSize=28.sp,fontWeight=FontWeight.Bold) }
@Composable fun PairLine(title:String,value:String) {
    Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
        Text(title,Modifier.weight(1f))
        Text(value,Modifier.weight(1f,false),fontWeight=FontWeight.SemiBold,fontFamily=mono,color=MaterialTheme.colorScheme.primary)
    }
}
@Composable fun Studio.NumberField(title:String,current:String,keyboard:KeyboardType=KeyboardType.Decimal,accept:(String)->Unit) {
    val focus=LocalFocusManager.current
    var text by remember { mutableStateOf(current) }
    var focused by remember { mutableStateOf(false) }
    Row(verticalAlignment=Alignment.CenterVertically) {
        OutlinedTextField(if(focused) text else current,{ text=it; accept(it) },
            modifier=Modifier.weight(1f).onFocusChanged {
                if(it.isFocused && !focused) text=current
                focused=it.isFocused
            },label={Text(title)},singleLine=true,textStyle=LocalTextStyle.current.copy(fontFamily=mono),
            keyboardOptions=KeyboardOptions(keyboardType=keyboard,imeAction=ImeAction.Done),
            keyboardActions=KeyboardActions(onDone={focus.clearFocus()}))
        if(focused) TextButton({focus.clearFocus()}) { Text(words("done")) }
    }
}
@Composable fun Studio.Ruler(title:String,value:Double,changeValue:(Double)->Unit) {
    val step=if(unit==2) 1/25.4 else 1/16.0
    val keyboard=if(unit==2) KeyboardType.Decimal else KeyboardType.Text
    NumberField("$title · ${dim(value)}",if(unit==2) decimal(value*25.4) else dim(value),keyboard) {
        parseMeasure(it,unit)?.takeIf { v -> v in 0.0..10000.0 }?.let(changeValue)
    }
    Row(verticalAlignment=Alignment.CenterVertically) {
        IconButton({changeValue(maxOf(0.0,value-step))}) { Icon(Icons.Default.RemoveCircleOutline,"−") }
        Canvas(Modifier.weight(1f).height(24.dp)) {
            for(i in 0..32) {
                val x=size.width*i/32
                val h=if(i%8==0) 1f else if(i%4==0) 0.7f else 0.4f
                drawLine(if(i==16) kiln else Color.Gray,Offset(x,0f),Offset(x,size.height*h),if(i==16) 6f else 2f)
            }
        }
        Text("±"+dim(step),Modifier.padding(start=6.dp),fontFamily=mono,fontSize=12.sp)
        IconButton({changeValue(minOf(10000.0,value+step))}) { Icon(Icons.Default.AddCircleOutline,"+") }
    }
}
@Composable fun Studio.Dimensions() {
    val t=words
    Choices(listOf("tile","grout","room"),page) { page=it }
    val room=draft
    var preview by remember(room) { mutableStateOf<Plan?>(null) }
    LaunchedEffect(room) {
        if(room.valid) preview=withContext(Dispatchers.Default) { Geometry.compute(room) }
    }
    Paper {
        when(page) {
            0 -> {
                Ruler(t("width"),draft.b) {draft=draft.copy(b=it)}
                Ruler(t("length"),draft.l) {draft=draft.copy(l=it)}
                Ruler(t("depth"),draft.depth) {draft=draft.copy(depth=it)}
            }
            1 -> {
                Ruler(t("joint"),draft.g) {draft=draft.copy(g=it)}
                joints.chunked(3).forEach { group ->
                    Row(Modifier.horizontalScroll(rememberScrollState())) {
                        group.forEach { v -> TextButton({draft=draft.copy(g=v)}) { Text(dim(v),fontFamily=mono) } }
                    }
                }
            }
            else -> RoomFields()
        }
    }
    if(!draft.valid) Text(t("invalid"),color=MaterialTheme.colorScheme.error)
    preview?.let { p -> if(p.slivers>0) Text("⚠ ${p.slivers} ${t("slivers")} < 25%",
        Modifier.fillMaxWidth().background(amber.copy(alpha=0.2f),RoundedCornerShape(14.dp)).padding(16.dp)) }
    if(r.isSample) Text(t("sample")+" → "+t("duplicate"))
}
@Composable fun Studio.RoomFields() {
    val t=words
    val focus=LocalFocusManager.current
    val options=KeyboardOptions(imeAction=ImeAction.Done)
    val actions=KeyboardActions(onDone={focus.clearFocus()})
    OutlinedTextField(draft.name,{ draft=draft.copy(name=it) },label={Text(t("name"))},singleLine=true,
        keyboardOptions=options,keyboardActions=actions)
    if(draft.shape==3) {
        fun update(points:List<P>) {
            draft=draft.copy(vertices=points,w=points.maxOf { it.x },h=points.maxOf { it.y })
        }
        draft.vertices.forEachIndexed { i,p ->
            fun replace(v:P)=update(draft.vertices.toMutableList().apply { set(i,v) })
            Text(t("vertex")+" ${i+1}")
            Ruler("X",p.x) { replace(p.copy(x=it)) }
            Ruler("Y",p.y) { replace(p.copy(y=it)) }
            if(draft.vertices.size>3) TextButton({update(draft.vertices.filterIndexed { j,_ -> j!=i })}) { Text(t("delete")) }
        }
        TextButton({update(draft.vertices+P(0.0,draft.h/2))}) { Text("+ "+t("vertex")) }
    } else {
        Ruler(t("width"),draft.w) {draft=draft.copy(w=it)}
        Ruler(t("length"),draft.h) {draft=draft.copy(h=it)}
        if(draft.shape!=0) {
            Ruler(t("hole")+" · "+t("width"),draft.notchW) {draft=draft.copy(notchW=it)}
            Ruler(t("hole")+" · "+t("length"),draft.notchH) {draft=draft.copy(notchH=it)}
        }
    }
    draft.holes.forEachIndexed { i,a ->
        fun replace(h:Hole) { draft=draft.copy(holes=draft.holes.toMutableList().apply { set(i,h) }) }
        HorizontalDivider()
        OutlinedTextField(a.name,{replace(a.copy(name=it))},label={Text(t("hole"))},singleLine=true,
            keyboardOptions=options,keyboardActions=actions)
        Ruler("X",a.x) {replace(a.copy(x=it))}
        Ruler("Y",a.y) {replace(a.copy(y=it))}
        Ruler(t("width"),a.w) {replace(a.copy(w=it))}
        Ruler(t("length"),a.h) {replace(a.copy(h=it))}
        TextButton({draft=draft.copy(holes=draft.holes.filterIndexed { j,_ -> i!=j })}) { Text(t("delete")) }
    }
}
@Composable fun Studio.Materials() {
    val t=words
    val p=plan ?: return
    val b=p.bom(store.pro,unit==2)
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(14.dp),
        verticalArrangement=Arrangement.spacedBy(13.dp)) {
        Heading(t("materials"))
        MenuTitle()
        Text(t.area(p,unit),fontFamily=mono)
        Paper {
            Row {
                listOf("whole","cuts","reuse").forEachIndexed { n,key ->
                    Column(Modifier.weight(1f).clickable { if(n==2 && !store.pro) panel="unlock" },
                        horizontalAlignment=Alignment.CenterHorizontally) {
                        Icon(if(n==0) Icons.Default.Rectangle else Icons.Default.ContentCut,null,tint=listOf(cobalt,kiln,Color(0xff247866))[n])
                        Text(if(n==2 && !store.pro) "Pro" else listOf(p.whole,p.cuts,p.reuse)[n].toString(),
                            fontWeight=FontWeight.Bold,fontFamily=mono,fontSize=24.sp)
                        Text(t(key),fontSize=13.sp)
                    }
                }
            }
        }
        Paper {
            PairLine(t("boxes"),b.boxes.toString())
            PairLine(t("total"),b.total.toString())
            var area by remember(r.id) { mutableStateOf(r.coverage>0) }
            Choices(listOf("perbox","coverage"),if(area) 1 else 0) {
                area=it==1
                if(!area) change(r.copy(coverage=0.0))
            }
            val factor=if(unit==2) 0.09290304 else 1.0
            if(area) NumberField(t("coverage")+(if(unit==2) " m²" else " ft²"),decimal(r.coverage*factor)) { input ->
                input.replace(',','.').toDoubleOrNull()?.let { if(it/factor in 0.01..10000.0) change(r.copy(coverage=it/factor)) }
            } else NumberField(t("perbox"),r.perBox.toString()) { input ->
                input.toIntOrNull()?.let { if(it in 1..10000) change(r.copy(perBox=it,coverage=0.0)) }
            }
            PairLine(t("waste"),"${r.waste}%")
            Slider(r.waste.toFloat(),{ change(r.copy(waste=it.toInt())) },valueRange=0f..50f,steps=49)
        }
        Paper {
            PairLine(t("mortar"),"${b.mortar} × "+(if(unit==2) "20 kg" else "50 lb"))
            Text(t("trowel"))
            Row(Modifier.horizontalScroll(rememberScrollState())) {
                joints.takeLast(3).forEachIndexed { n,v ->
                    FilterChip(r.trowel==n,{change(r.copy(trowel=n))},{ Text(dim(v)) })
                }
            }
            HorizontalDivider()
            PairLine(t("grout"),decimal(b.weight)+(if(unit==2) " kg" else " lb"))
            PairLine(t("bags"),"${b.bags} × "+(if(unit==2) "5 kg" else "10 lb"))
        }
        Paper {
            Action(t("cutlist"),Icons.Default.ContentCut) { panel=if(r.pattern>=3 && !store.pro) "unlock" else "cutlist" }
            Button({ export("pdf") },Modifier.fillMaxWidth().testTag("pdf"),enabled=!exporting) { Text(t("pdf")) }
            Action(t("share")+" · 1080 × 1350",Icons.Default.Share,"share") { panel="share" }
        }
    }
}
@Composable fun Studio.Settings() {
    val t=words
    Paper {
        Action(t("language")+" · "+languageNames[languages.indexOf(book.lang)],Icons.Default.Language,"language") { panel="language" }
        Action(t("privacy"),Icons.Default.Lock,"privacy") { privacy() }
        Action(t("terms"),Icons.Default.Description,"terms") { terms() }
        Action(t("units")+" · "+t(units[unit]),Icons.Default.Straighten,"units") { panel="units" }
        Action(t("rate"),Icons.Default.StarOutline,"rate") { link("market://details?id=com.qunsheng.tilegrid") }
        Action(t("unlock")+(if(store.pro) " ✓" else ""),Icons.Default.Diamond,"unlock") { panel="unlock" }
        Action(t("manage"),Icons.Default.CreditCard,"manage") {
            link("https://play.google.com/store/account/subscriptions")
        }
        Text(t("renewal"),style=MaterialTheme.typography.bodySmall)
    }
}
@Composable fun Studio.Projects() {
    val t=words
    val launcher=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> uri?.let { restore(it) } }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(14.dp),
        verticalArrangement=Arrangement.spacedBy(13.dp)) {
        Heading(t("projects"))
        Paper {
            if(store.pro) {
                PairLine(t("combined"),t.area(plans.values.sumOf { it.area },unit))
                val counts=plans.values.map { it.bom(true,unit==2) }
                PairLine(t("boxes"),counts.sumOf { it.boxes }.toString())
                PairLine(t("mortar"),counts.sumOf { it.mortar }.toString())
            } else Action(t("combined")+" · Pro",Icons.Default.Folder) { panel="unlock" }
            book.rooms.forEach { room ->
                var menu by remember(room.id) { mutableStateOf(false) }
                Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)) {
                    val p=plans[room.id]
                    if(p!=null) Map(p,Modifier.size(48.dp),0)
                    Column(Modifier.weight(1f).clickable { save(book.copy(selected=room.id)); tab=0 }) {
                        Text(t.title(room),fontWeight=FontWeight.Bold)
                        if(p!=null) Text("${t.area(p,unit)} · ${p.bom(store.pro,unit==2).boxes} ${t("boxes")}",fontSize=12.sp)
                    }
                    Box {
                        IconButton({menu=true}) { Icon(Icons.Default.MoreVert,t("room")) }
                        DropdownMenu(menu,{menu=false}) {
                            DropdownMenuItem({Text(t("duplicate"))},{
                                menu=false
                                submit(room.copy(id=UUID.randomUUID().toString(),name=t.title(room)+" 2",isSample=false))
                            })
                            DropdownMenuItem({Text(t("delete"))},{
                                menu=false; alert="delete"; confirm={ save(book.remove(room)) }
                            })
                        }
                    }
                }
            }
            Action(t("add"),Icons.Default.AddCircle,"add") { submit(Room()) }
        }
        Paper {
            Row(verticalAlignment=Alignment.CenterVertically) {
                plan?.let { Map(it,Modifier.size(50.dp,65.dp),4,true) }
                Action(t("share")+" · 1080 × 1350",Icons.Default.Share,"share") { panel="share" }
            }
        }
        Heading(t("settings"))
        Settings()
        Paper {
            Action(t("backup"),Icons.Default.Save) { export("json") }
            Action(t("import"),Icons.Default.FileOpen) { launcher.launch(arrayOf("application/json","text/plain")) }
            Action(t("feedback"),Icons.Default.Email) { link("mailto:lineascription@gmail.com") }
        }
    }
}
@Composable fun Studio.Share() {
    val t=words
    var hide by remember { mutableStateOf(true) }
    val hidden=hide
    val room=r
    val u=unit
    val paid=store.pro
    var image by remember(hidden,room,t,u,paid) { mutableStateOf<android.graphics.Bitmap?>(null) }
    LaunchedEffect(hidden,room,t,u,paid) {
        image=withContext(Dispatchers.Default) {
            Drawing.card(Geometry.compute(room),t,u,hidden,paid)
        }
    }
    image?.let { Image(it.asImageBitmap(),null,Modifier.fillMaxWidth().aspectRatio(0.8f)) } ?: CircularProgressIndicator()
    Row(verticalAlignment=Alignment.CenterVertically) {
        Text(t("hide"),Modifier.weight(1f))
        Switch(hide,{hide=it},Modifier.testTag("hide"))
    }
    Button({export("png",image)},Modifier.fillMaxWidth(),enabled=image!=null) { Text(t("share")) }
    OutlinedButton({image?.let { savePhoto(it) }},Modifier.fillMaxWidth(),enabled=image!=null) { Text(t("photos")) }
}
@Composable fun Studio.Paywall() {
    val t=words
    var hero by remember { mutableStateOf<Plan?>(null) }
    LaunchedEffect(Unit) {
        store.refresh()
        hero=withContext(Dispatchers.Default) { Geometry.compute(demos[0]) }
    }
    Column(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.surface)) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
            Box(Modifier.fillMaxWidth().height(210.dp).background(cobalt)) {
                hero?.let { Map(it,Modifier.fillMaxSize(),28,true) }
                IconButton({panel=""},Modifier.align(Alignment.TopEnd).testTag("close")) { Icon(Icons.Default.Cancel,t("cancel"),tint=Color.White) }
            }
            Column(Modifier.padding(16.dp),verticalArrangement=Arrangement.spacedBy(12.dp)) {
                Heading(t("unlock"))
                Text(t("renewal"),style=MaterialTheme.typography.bodySmall)
                Row(Modifier.fillMaxWidth()) {
                    TextButton({privacy()},Modifier.weight(1f).testTag("privacy")) { Text(t("privacy")) }
                    TextButton({terms()},Modifier.weight(1f).testTag("terms")) { Text(t("terms")) }
                }
                @Composable fun Feature(label:String,free:String,paid:String="✓") {
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Text(label,Modifier.weight(2f))
                        Text(free,Modifier.weight(1f))
                        Text(paid,Modifier.weight(1f).background(cobalt.copy(alpha=0.1f)).padding(6.dp),color=MaterialTheme.colorScheme.primary)
                    }
                }
                Feature(t("features"),t("free"),"Pro")
                Feature(t("room"),"1",t("unlimited"))
                Feature(t("grid")+" · "+t("half")+" · "+t("third"),"✓")
                Feature(t("share"),"✓")
                for(key in listOf("combined","hole","herring","reuse","pdf")) Feature((if(key=="herring") "45° · " else "")+t(key),"–")
            }
        }
        HorizontalDivider()
        Column(Modifier.padding(12.dp),horizontalAlignment=Alignment.CenterHorizontally) {
            val price=store.displayPrice?.let { it+" "+t("per_year") }
            if(store.loading) CircularProgressIndicator()
            else {
                if(store.pro) Text("✓ "+t("unlock")+(price?.let { " · $it" } ?: ""))
                if(price==null) Button({store.refresh()},Modifier.fillMaxWidth().testTag("retry")) { Text(t("retry")) }
                else if(!store.pro) Button({store.buy()},Modifier.fillMaxWidth()) { Text(t("subscribe")+" · "+price) }
            }
            store.status?.let { Text(t(it)) }
            TextButton({store.refresh(true)},enabled=!store.loading) { Text(t("restore")) }
        }
    }
}
