import java.io.InputStream;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.Statement;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.apache.commons.codec.digest.DigestUtils;
import org.pentaho.di.core.database.Database;
import org.pentaho.di.core.database.map.DatabaseConnectionMap;
import org.pentaho.di.trans.Trans;
import org.pentaho.di.trans.TransAdapter;

private final String[] keyFields={"DateKey","HourKey","LocationKey","SourceKey","LoadDateKey"};
private final String[] measures={"Temperature_C","Dewpoint_C","Humidity_Pct","Precip_mm","WindSpeed_ms"};
private Connection sql;
private PreparedStatement stage;
private final List<String[]> rejected=new ArrayList<String[]>();
private Path input;
private String feed,hash,fileName,outcome,archiveDay,report;
private boolean successful;
private int batch;
private long inputSize;

public boolean processRow(StepMetaInterface smi, StepDataInterface sdi) throws KettleException {
    Object[] row=getRow();
    try {
        if (row==null) {
            if (batch>0) {
                if ("LOAD".equals(outcome)) sendChanges();
                Object[] control=new Object[data.outputRowMeta.size()];
                get(Fields.Out,"FinalizeOnly").setValue(control,Long.valueOf(1));
                putRow(data.outputRowMeta,control);
            }
            setOutputDone();
            return false;
        }
        if (batch==0) begin(row);
        if ("LOAD".equals(outcome)) prepare(row);
        return true;
    } catch (Exception failure) {
        report=failure.toString();
        throw new KettleException("Weather ETL batch "+batch+" failed",failure);
    }
}

private Path projectSql(Trans trans) {
    String file=trans.getTransMeta().getFilename();
    Path transFile=file.startsWith("file:")?Paths.get(URI.create(file)):Paths.get(file);
    return transFile.toAbsolutePath().normalize().getParent().getParent().getParent().resolve("PJICO_DWH/sql");
}

private Database openIndependent(Trans trans) throws Exception {
    Database db=new Database(trans,trans.getTransMeta().findDatabase("PJICO_DWH"));
    db.shareVariablesWith(trans);
    db.connect();
    db.getConnection().setAutoCommit(true);
    return db;
}

private void begin(Object[] row) throws Exception {
    final Trans trans=getTrans();
    feed=getVariable("METAR_FEED","NP").toUpperCase(Locale.ROOT);
    if (!"NP".equals(feed)&&!"AWC".equals(feed)&&!"IEM".equals(feed)) throw new KettleException("Unknown source "+feed);
    input=Paths.get(get(Fields.In,"StagedFilePath").getString(row));
    fileName=input.getFileName().toString();
    hash=get(Fields.In,"StagedDigest").getString(row).toLowerCase(Locale.ROOT);
    inputSize=Files.size(input);
    Database logging=openIndependent(trans);
    PreparedStatement p=logging.getConnection().prepareStatement(
            "INSERT etl.BatchLog(JobName,StartedAt,Status,RowsRead,RowsInserted,RowsUpdated,RowsSkipped,RowsRejected) "
            +"OUTPUT inserted.BatchId VALUES(?,SYSUTCDATETIME(),'RUNNING',0,0,0,0,0)");
    try {
        p.setString(1,"NP".equals(feed)?"J_LOAD_NP_HOURLY":"J_LOAD_METAR");
        ResultSet r=p.executeQuery();
        try {
            if (!r.next()) throw new KettleException("Weather batch number was not returned");
            batch=r.getInt(1);
        } finally { r.close(); }
    } finally { p.close(); logging.disconnect(); }

    trans.getTransListeners().add(0,new TransAdapter() {
        public void transFinished(Trans finished) {
            if (finished.isStopped()) setErrors(1);
            if (finished.getErrors()!=0) return;
            try { verifyBeforeCommit(); successful=true; }
            catch (Exception failure) { report=failure.toString(); setErrors(1); logError("Weather transaction finalization failed",failure); }
        }
    });
    trans.addTransListener(new TransAdapter() {
        public void transFinished(Trans finished) throws KettleException {
            try {
                if (successful && finished.getErrors()==0 && !finished.isStopped()) verifyAndArchive(finished);
                else recordFailure(finished);
            } catch (Exception failure) {
                setErrors(1);
                throw new KettleException("Weather post-transaction processing failed for "+batch,failure);
            }
        }
    });
    obtainTransaction(trans);
    createStaging(row);
    String name="NP".equals(feed)?"29_pentaho_np_load.sql":"30_pentaho_metar_load.sql";
    String file=Files.readString(projectSql(trans).resolve(name),StandardCharsets.UTF_8);
    commands=file.split("(?m)^-- PENTAHO_FINALIZE\\s*$",2);
    Statement gate=sql.createStatement();
    try {
        ResultSet r=gate.executeQuery(Files.readString(projectSql(trans).resolve("31_pentaho_weather_file_gate.sql"),StandardCharsets.UTF_8));
        try {
            if (!r.next()) throw new KettleException("Weather file registration did not return an outcome");
            outcome=r.getString("Outcome");
            archiveDay=r.getString("ArchiveDay");
        } finally { r.close(); }
    } finally { gate.close(); }
    if (!"LOAD".equals(outcome)) {
        Statement duplicate=sql.createStatement();
        try { duplicate.executeUpdate("UPDATE #NativeRun SET LoadRequired=0"); }
        finally { duplicate.close(); }
        return;
    }
    stage=sql.prepareStatement("NP".equals(feed)
        ? "INSERT #NpInput VALUES(?,CONVERT(datetime2(0),?,126),?,?,?,?,?,?)"
        : "INSERT #MetarInput VALUES(?,CONVERT(datetime2(0),?,126),?,?,?,?,?,?,?,?)");
}

private String[] commands;

private void obtainTransaction(Trans trans) throws Exception {
    Database handle = new Database(trans,trans.getTransMeta().findDatabase("PJICO_DWH"));
    handle.shareVariablesWith(trans);
    Database managed=DatabaseConnectionMap.getInstance().getDatabase(trans.getTransactionId(),null,handle);
    if (managed==null) {
        handle.connect(trans.getTransactionId(),null);
        managed=handle;
    }
    sql=managed.getConnection();
    if (sql==null || sql.getAutoCommit()) throw new KettleException("Pentaho transactional connection is required");
}

private void createStaging(Object[] row) throws Exception {
    Statement st=sql.createStatement();
    try {
        st.execute("CREATE TABLE #NativeRun(BatchId int,FileName nvarchar(260),FileHash char(40),FileSize bigint,"
            +"Feed varchar(10),LocationCode varchar(10),IsHistory bit,Retrieved datetime2(0),SourceKey int,LoadRequired bit NOT NULL DEFAULT 1);"
            +"CREATE TABLE #NativeReject(RowContent nvarchar(max) NULL,Reason nvarchar(1000) NOT NULL);"
            +("NP".equals(feed)
                ? "CREATE TABLE #NpInput(RowNumber int,ObservationUtc datetime2(0),Temperature_C decimal(6,2),Humidity_Pct decimal(5,2),"
                    +"Precip_mm decimal(10,3),WindSpeed_ms decimal(8,3),InputCount int,LocationKey int);"
                : "CREATE TABLE #MetarInput(Ordinal int,Observed datetime2(0),StationIcao varchar(4),IsCorrection bit,Temp decimal(6,2),"
                    +"Dew decimal(6,2),Rh decimal(5,2),Rain decimal(10,3),Wind decimal(8,3),InputCount int);"));
    } finally { st.close(); }
    String location=getVariable("NP_LOCATION","");
    Matcher locationInFile=Pattern.compile("(?i)^np_(N\\d{2}-\\d{2})_").matcher(fileName);
    if ("NP".equals(feed) && locationInFile.find()) {
        if (!location.isEmpty() && !location.equalsIgnoreCase(locationInFile.group(1)))
            throw new KettleException("NP location parameter disagrees with filename");
        location=locationInFile.group(1).toUpperCase(Locale.ROOT);
    }
    if ("NP".equals(feed) && !location.matches("N\\d{2}-\\d{2}"))
        throw new KettleException("NP file needs a valid location code");
    Matcher timestamp=Pattern.compile("_(\\d{8}T\\d{4})(?:\\.[^.]+)$").matcher(fileName);
    LocalDateTime retrieved=timestamp.find()
        ? LocalDateTime.parse(timestamp.group(1),DateTimeFormatter.ofPattern("uuuuMMdd'T'HHmm"))
        : LocalDateTime.ofInstant(Files.getLastModifiedTime(input).toInstant(),ZoneOffset.UTC);
    PreparedStatement p=sql.prepareStatement("INSERT #NativeRun VALUES(?,?,?,?,?,?,?,CONVERT(datetime2(0),?,126),?,DEFAULT)");
    try {
        p.setInt(1,batch); p.setString(2,fileName); p.setString(3,hash); p.setLong(4,inputSize);
        p.setString(5,feed); p.setString(6,location);
        boolean history=fileName.toLowerCase(Locale.ROOT).endsWith("_history.csv")
            || (!fileName.toLowerCase(Locale.ROOT).endsWith("_periodic.csv")
                && "History".equalsIgnoreCase(getVariable("NP_CHANNEL","Periodic")));
        p.setBoolean(7,history);
        p.setString(8,retrieved.format(DateTimeFormatter.ofPattern("uuuu-MM-dd'T'HH:mm:ss")));
        p.setLong(9,get(Fields.In,"LookupSourceKey").getInteger(row).longValue());
        p.executeUpdate();
    } finally { p.close(); }
}

private void prepare(Object[] row) throws Exception {
    String reason=get(Fields.In,"RejectReason").getString(row);
    if (reason!=null) {
        rejected.add(new String[]{get(Fields.In,"RawObservation").getString(row),reason.substring(0,Math.min(1000,reason.length()))});
        return;
    }
    stage.setLong(1,get(Fields.In,"LineOrdinal").getInteger(row).longValue());
    stage.setString(2,get(Fields.In,"ObservedText").getString(row));
    int pos=3;
    if (!"NP".equals(feed)) {
        stage.setString(pos++,get(Fields.In,"Subject").getString(row));
        stage.setBoolean(pos++,get(Fields.In,"Correction").getBoolean(row).booleanValue());
    }
    stage.setBigDecimal(pos++,get(Fields.In,"Temperature").getBigNumber(row));
    if (!"NP".equals(feed)) stage.setBigDecimal(pos++,get(Fields.In,"Dewpoint").getBigNumber(row));
    stage.setBigDecimal(pos++,get(Fields.In,"Humidity").getBigNumber(row));
    stage.setBigDecimal(pos++,get(Fields.In,"Rain").getBigNumber(row));
    stage.setBigDecimal(pos++,get(Fields.In,"Wind").getBigNumber(row));
    stage.setLong(pos++,get(Fields.In,"InputCount").getInteger(row).longValue());
    if ("NP".equals(feed)) stage.setLong(pos,get(Fields.In,"ResolvedLocationKey").getInteger(row).longValue());
    stage.addBatch();
}

private void sendChanges() throws Exception {
    try { stage.executeBatch(); } finally { stage.close(); }
    PreparedStatement p=sql.prepareStatement("INSERT #NativeReject VALUES(?,?)");
    try {
        for (String[] reject:rejected) { p.setString(1,reject[0]); p.setString(2,reject[1]); p.addBatch(); }
        p.executeBatch();
    } finally { p.close(); }
    // Close the JDBC cursor before Insert/Update starts using the same connection.
    List<Object[]> changes=new ArrayList<Object[]>();
    Statement query=sql.createStatement();
    try {
      ResultSet r=query.executeQuery(commands[0]);
      try {
        while (r.next()) {
            Object[] output=new Object[data.outputRowMeta.size()];
            for (String key:keyFields) get(Fields.Out,key).setValue(output,Long.valueOf(r.getLong(key)));
            for (String measure:measures) get(Fields.Out,measure).setValue(output,r.getBigDecimal(measure));
            get(Fields.Out,"BatchId_DD").setValue(output,Long.valueOf(r.getLong("BatchId_DD")));
            get(Fields.Out,"ObservationUtc").setValue(output,r.getTimestamp("ObservationUtc"));
            get(Fields.Out,"UpdatedAt").setValue(output,r.getTimestamp("UpdatedAt"));
            get(Fields.Out,"ChannelName").setValue(output,r.getString("ChannelName"));
            get(Fields.Out,"MessageType").setValue(output,r.getString("MessageType"));
            get(Fields.Out,"CompletenessLevel").setValue(output,r.getString("CompletenessLevel"));
            get(Fields.Out,"FinalizeOnly").setValue(output,Long.valueOf(0));
            changes.add(output);
        }
      } finally { r.close(); }
    } finally { query.close(); }
    for (Object[] change:changes) putRow(data.outputRowMeta,change);
    logBasic("Prepared "+changes.size()+" rows for Pentaho Insert/Update; rejected "+rejected.size()+" rows");
}

private void verifyBeforeCommit() throws Exception {
    PreparedStatement statement=sql.prepareStatement("SELECT 1 FROM etl.BatchLog WHERE BatchId=? AND Status='SUCCESS'");
    try {
        statement.setInt(1,batch);
        ResultSet result=statement.executeQuery();
        try {
            if (!result.next()) throw new KettleException("Pentaho Execute SQL Script did not complete this batch");
        } finally { result.close(); }
    } finally { statement.close(); }
    InputStream bytes=Files.newInputStream(input);
    try {
        if (!hash.equals(DigestUtils.sha1Hex(bytes))) throw new KettleException("Staged file changed while loading: "+fileName);
    } finally { bytes.close(); }
}

private void verifyAndArchive(Trans trans) throws Exception {
    Database db=openIndependent(trans);
    PreparedStatement p=db.getConnection().prepareStatement(
            "SELECT CONVERT(char(8),EndedAt,112) FROM etl.BatchLog WHERE BatchId=? AND Status='SUCCESS'");
    try {
        p.setInt(1,batch);
        ResultSet rows=p.executeQuery();
        try {
            if (!rows.next()) throw new KettleException("Committed weather batch not visible: "+batch);
            if (archiveDay==null) archiveDay=rows.getString(1);
        } finally { rows.close(); }
    } finally { p.close(); db.disconnect(); }
    InputStream bytes=Files.newInputStream(input);
    try {
        if (!hash.equals(DigestUtils.sha1Hex(bytes))) throw new KettleException("Staged file changed: "+fileName);
    } finally { bytes.close(); }
    Path sourceFolder=input.getParent().getParent();
    Path target="DUPLICATE".equals(outcome) ? sourceFolder.resolve("duplicate")
        : sourceFolder.resolve("processed").resolve(archiveDay);
    Files.createDirectories(target);
    try {
        Files.move(input,target.resolve(fileName));
    } catch (FileAlreadyExistsException collision) {
        Path duplicate=sourceFolder.resolve("duplicate");
        Files.createDirectories(duplicate);
        Files.move(input,duplicate.resolve(batch+"_"+fileName));
    }
    logBasic("Committed "+feed+" batch "+batch+"; archive outcome: "+outcome);
}

private void recordFailure(Trans trans) throws Exception {
    Database db=openIndependent(trans);
    try {
        Connection connection=db.getConnection();
        String detail=report==null?"Pentaho transformation failed before commit":report;
        PreparedStatement b=connection.prepareStatement(
            "UPDATE etl.BatchLog SET Status='FAILED',EndedAt=SYSUTCDATETIME(),ErrorMessage=?,RowsRejected=? WHERE BatchId=? AND Status='RUNNING';");
        try {
            b.setString(1,detail.substring(0,Math.min(2000,detail.length())));
            b.setInt(2,rejected.size()); b.setInt(3,batch); b.executeUpdate();
        } finally { b.close(); }
        PreparedStatement f=connection.prepareStatement(
            "UPDATE etl.FileLog SET Status='ERROR',BatchId=? WHERE SourceCode=? AND FileHash=? AND Status IN ('NEW','ERROR');"
            +"IF NOT EXISTS(SELECT 1 FROM etl.FileLog WHERE SourceCode=? AND FileHash=?) "
            +"INSERT etl.FileLog(SourceCode,FileName,FileHash,FileSize,DownloadedAt,Status,BatchId,RowsRead) "
            +"VALUES(?,?,?,?,SYSUTCDATETIME(),'ERROR',?,0);");
        try {
            f.setInt(1,batch); f.setString(2,feed); f.setString(3,hash); f.setString(4,feed); f.setString(5,hash);
            f.setString(6,feed); f.setString(7,fileName); f.setString(8,hash); f.setLong(9,inputSize); f.setInt(10,batch);
            f.execute();
        } finally { f.close(); }
        PreparedStatement p=connection.prepareStatement("INSERT etl.RejectLog(BatchId,SourceCode,FileName,RowContent,Reason) VALUES(?,?,?,?,?)");
        try {
            for (String[] reject:rejected) {
                p.setInt(1,batch); p.setString(2,feed); p.setString(3,fileName);
                p.setString(4,reject[0]); p.setString(5,reject[1]); p.addBatch();
            }
            p.executeBatch();
        } finally { p.close(); }
    } finally { db.disconnect(); }
}
