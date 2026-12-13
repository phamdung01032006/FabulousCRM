#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region Public

// Kiểm tra nhu cầu có đủ điều kiện tham gia đối sánh hay không (M01).
//
// Tham số:
//  DemandRef - CatalogRef.PurchaseDemands - Nhu cầu cần kiểm tra.
//  CheckDate - Date                       - Thời điểm kiểm tra hiệu lực (mặc định CurrentSessionDate).
//
// Trả về:
//  Boolean - True nếu nhu cầu hợp lệ, còn mở, còn hạn và chưa có cam kết cọc.
//
Function IsDemandEligible(DemandRef, CheckDate = Undefined) Export

	DemandData = ReadDemandData(DemandRef, CheckDate);
	If DemandData = Undefined Then
		Return False;
	EndIf;

	Return DemandData.IsEligibleForMatching;

EndFunction

// Kiểm tra 7 điều kiện lọc cứng H01-H07 giữa nhu cầu và xe (M02).
//
// Tham số:
//  DemandData  - Structure - Dữ liệu nhu cầu (từ ReadDemandData hoặc FindDemandsForVehicle).
//  VehicleData - Structure - Dữ liệu xe gồm Status, ListPrice, Model, ProductionYear, Mileage, Transmission, SeatCount.
//
// Trả về:
//  Boolean - True nếu xe thỏa mãn toàn bộ điều kiện bắt buộc.
//
Function CheckHardConstraints(DemandData, VehicleData) Export

	// H01: Xe phải đang mở bán (Available)
	If VehicleData.Status <> Enums.VehicleStatus.Available Then
		Return False;
	EndIf;

	// H02: Dòng xe phải nằm trong danh sách AcceptedModels của nhu cầu
	If DemandData.AcceptedModels.Find(VehicleData.Model) = Undefined Then
		Return False;
	EndIf;

	// H03: Giá mở bán > 0 và không vượt quá ngân sách
	If VehicleData.ListPrice <= 0 Or VehicleData.ListPrice > DemandData.Budget Then
		Return False;
	EndIf;

	// H04: Năm sản xuất đạt tối thiểu
	If DemandData.MinYear > 0 And VehicleData.ProductionYear < DemandData.MinYear Then
		Return False;
	EndIf;

	// H05: Số km không vượt giới hạn (nếu khách có giới hạn)
	If DemandData.LimitMileage And VehicleData.Mileage > DemandData.MaxMileage Then
		Return False;
	EndIf;

	// H06: Hộp số đáp ứng yêu cầu (Any = không phân biệt)
	If ValueIsFilled(DemandData.Transmission)
		And DemandData.Transmission <> Enums.TransmissionType.Any
		And VehicleData.Transmission <> DemandData.Transmission Then
		Return False;
	EndIf;

	// H07: Số chỗ đạt tối thiểu
	If DemandData.MinSeats > 0 And VehicleData.SeatCount < DemandData.MinSeats Then
		Return False;
	EndIf;

	Return True;

EndFunction

// Tính điểm phù hợp theo trọng số 30/25/20/15/10 và công thức chuẩn hóa 100 điểm (M03).
//
// Tham số:
//  DemandData  - Structure - Dữ liệu nhu cầu.
//  VehicleData - Structure - Dữ liệu xe.
//
// Trả về:
//  Structure - Score, PricePoints, VariantPoints, ColorPoints, YearPoints, MileagePoints, AppliedWeight, Explanation.
//
Function CalculateMatchingScore(DemandData, VehicleData) Export

	AppliedWeight = 0;

	// 1. Giá [30]: <= 90% ngân sách được 30, còn lại 20
	AppliedWeight = AppliedWeight + 30;
	If DemandData.Budget > 0 And VehicleData.ListPrice <= DemandData.Budget * 0.9 Then
		PricePoints = 30;
	Else
		PricePoints = 20;
	EndIf;

	// 2. Phiên bản [25]: chỉ tính trọng số khi khách có yêu cầu PreferredVariant
	VariantPoints = 0;
	If ValueIsFilled(DemandData.PreferredVariant) Then
		AppliedWeight = AppliedWeight + 25;
		If VehicleData.Variant = DemandData.PreferredVariant Then
			VariantPoints = 25;
		EndIf;
	EndIf;

	// 3. Màu sắc [20]: chỉ tính trọng số khi khách có yêu cầu PreferredColor
	ColorPoints = 0;
	If ValueIsFilled(DemandData.PreferredColor) Then
		AppliedWeight = AppliedWeight + 20;
		If VehicleData.Color = DemandData.PreferredColor Then
			ColorPoints = 20;
		EndIf;
	EndIf;

	// 4. Năm sản xuất [15]: mới hơn tối thiểu được 15, bằng được 10
	AppliedWeight = AppliedWeight + 15;
	If VehicleData.ProductionYear > DemandData.MinYear Then
		YearPoints = 15;
	Else
		YearPoints = 10;
	EndIf;

	// 5. Số km [10]: chỉ tính trọng số khi khách bật LimitMileage
	MileagePoints = 0;
	If DemandData.LimitMileage Then
		AppliedWeight = AppliedWeight + 10;
		If VehicleData.Mileage <= DemandData.MaxMileage * 0.8 Then
			MileagePoints = 10;
		Else
			MileagePoints = 5;
		EndIf;
	EndIf;

	TotalPoints = PricePoints + VariantPoints + ColorPoints + YearPoints + MileagePoints;
	Score = ?(AppliedWeight > 0, Round(TotalPoints * 100 / AppliedWeight, 2), 0);

	Explanation = StrTemplate(
		"Giá: %1/30; Phiên bản: %2/%3; Màu: %4/%5; Năm: %6/15; Km: %7/%8 => %9",
		PricePoints,
		VariantPoints, ?(ValueIsFilled(DemandData.PreferredVariant), 25, 0),
		ColorPoints, ?(ValueIsFilled(DemandData.PreferredColor), 20, 0),
		YearPoints,
		MileagePoints, ?(DemandData.LimitMileage, 10, 0),
		StrTemplate("%1/%2 (%3đ)", TotalPoints, AppliedWeight, Score));

	Result = New Structure;
	Result.Insert("Score", Score);
	Result.Insert("PricePoints", PricePoints);
	Result.Insert("VariantPoints", VariantPoints);
	Result.Insert("ColorPoints", ColorPoints);
	Result.Insert("YearPoints", YearPoints);
	Result.Insert("MileagePoints", MileagePoints);
	Result.Insert("AppliedWeight", AppliedWeight);
	Result.Insert("Explanation", Left(Explanation, 500));

	Return Result;

EndFunction

// Lưu hoặc cập nhật kết quả đối sánh trong InformationRegister.MatchingResults (MR01).
// Giữ nguyên RelationStatus nếu nhân viên đã ghi nhận Interested / Rejected / Reserved.
//
// Tham số:
//  DemandRef      - CatalogRef.PurchaseDemands - Nhu cầu mua xe.
//  VehicleRef     - CatalogRef.Vehicles        - Xe được đánh giá.
//  ScoreResult    - Structure                  - Kết quả từ CalculateMatchingScore.
//  PriceSnapshot  - Number                     - Giá mở bán tại thời điểm đối sánh.
//  DemandRevision - Number                     - Phiên bản tiêu chí nhu cầu.
//  Eligible       - Boolean                    - Xe còn khả dụng và đạt lọc cứng hay không.
//  TriggerRef     - DocumentRef / Undefined    - Chứng từ kích hoạt (nếu có).
//
Procedure SaveMatchingResult(DemandRef, VehicleRef, ScoreResult, PriceSnapshot, DemandRevision, Eligible, TriggerRef = Undefined) Export

	Now = CurrentSessionDate();

	RecordManager = InformationRegisters.MatchingResults.CreateRecordManager();
	RecordManager.Demand = DemandRef;
	RecordManager.Vehicle = VehicleRef;
	RecordManager.Read();

	If Not RecordManager.Selected() Then
		RecordManager.Demand = DemandRef;
		RecordManager.Vehicle = VehicleRef;
		RecordManager.DetectedAt = Now;
		RecordManager.RelationStatus = Enums.MatchRelationStatus.Suggested;
	Else
		If Not ValueIsFilled(RecordManager.DetectedAt) Then
			RecordManager.DetectedAt = Now;
		EndIf;
		If Not ValueIsFilled(RecordManager.RelationStatus)
			Or (RecordManager.RelationStatus = Enums.MatchRelationStatus.Closed And Eligible) Then
			RecordManager.RelationStatus = Enums.MatchRelationStatus.Suggested;
		EndIf;
	EndIf;

	RecordManager.Score = ScoreResult.Score;
	RecordManager.PricePoints = ScoreResult.PricePoints;
	RecordManager.VariantPoints = ScoreResult.VariantPoints;
	RecordManager.ColorPoints = ScoreResult.ColorPoints;
	RecordManager.YearPoints = ScoreResult.YearPoints;
	RecordManager.MileagePoints = ScoreResult.MileagePoints;
	RecordManager.AppliedWeight = ScoreResult.AppliedWeight;
	RecordManager.Eligible = Eligible;
	RecordManager.PriceSnapshot = PriceSnapshot;
	RecordManager.DemandRevision = DemandRevision;
	RecordManager.CalculatedAt = Now;
	RecordManager.Explanation = ScoreResult.Explanation;

	If ValueIsFilled(TriggerRef) Then
		RecordManager.TriggerRef = TriggerRef;
	EndIf;

	SetPrivilegedMode(True);
	Try
		RecordManager.Write();
	Except
		SetPrivilegedMode(False);
		Raise;
	EndTry;
	SetPrivilegedMode(False);

EndProcedure

// Tìm toàn bộ xe đang mở bán phù hợp với một nhu cầu, ghi MatchingResults và xếp hạng giảm dần (M04).
//
// Tham số:
//  DemandRef  - CatalogRef.PurchaseDemands - Nhu cầu cần tìm xe.
//  TriggerRef - DocumentRef / Undefined    - Chứng từ kích hoạt (nếu có).
//
// Trả về:
//  ValueTable - Bảng kết quả xếp hạng giảm dần theo Score.
//
Function FindVehiclesForDemand(DemandRef, TriggerRef = Undefined) Export

	ResultTable = NewMatchResultTable();
	DemandData = ReadDemandData(DemandRef);
	If DemandData = Undefined Or Not DemandData.IsEligibleForMatching Then
		MarkDemandSuggestionsIneligible(DemandRef, Undefined, 0, TriggerRef);
		Return ResultTable;
	EndIf;

	Query = New Query;
	Query.Text =
	"SELECT
	|	Availability.Vehicle AS Vehicle,
	|	Availability.Status AS Status,
	|	Availability.ListPrice AS ListPrice,
	|	Vehicles.Model AS Model,
	|	Vehicles.Variant AS Variant,
	|	Vehicles.Color AS Color,
	|	Vehicles.ProductionYear AS ProductionYear,
	|	Vehicles.Mileage AS Mileage,
	|	Vehicles.Transmission AS Transmission,
	|	Vehicles.SeatCount AS SeatCount
	|FROM
	|	InformationRegister.VehicleAvailability.SliceLast(, Status = VALUE(Enum.VehicleStatus.Available)) AS Availability
	|		INNER JOIN Catalog.Vehicles AS Vehicles
	|		ON Availability.Vehicle = Vehicles.Ref
	|			AND NOT Vehicles.DeletionMark";

	MatchedVehicles = New Array;
	Selection = Query.Execute().Select();
	While Selection.Next() Do
		VehicleData = New Structure;
		VehicleData.Insert("Vehicle", Selection.Vehicle);
		VehicleData.Insert("Status", Selection.Status);
		VehicleData.Insert("ListPrice", Selection.ListPrice);
		VehicleData.Insert("Model", Selection.Model);
		VehicleData.Insert("Variant", Selection.Variant);
		VehicleData.Insert("Color", Selection.Color);
		VehicleData.Insert("ProductionYear", Selection.ProductionYear);
		VehicleData.Insert("Mileage", Selection.Mileage);
		VehicleData.Insert("Transmission", Selection.Transmission);
		VehicleData.Insert("SeatCount", Selection.SeatCount);

		If Not CheckHardConstraints(DemandData, VehicleData) Then
			Continue;
		EndIf;

		ScoreResult = CalculateMatchingScore(DemandData, VehicleData);
		SaveMatchingResult(
			DemandRef,
			Selection.Vehicle,
			ScoreResult,
			Selection.ListPrice,
			DemandData.DemandRevision,
			True,
			TriggerRef);

		MatchedVehicles.Add(Selection.Vehicle);

		Row = ResultTable.Add();
		Row.Demand = DemandRef;
		Row.Vehicle = Selection.Vehicle;
		Row.Score = ScoreResult.Score;
		Row.PriceSnapshot = Selection.ListPrice;
		Row.DemandRevision = DemandData.DemandRevision;
		Row.Explanation = ScoreResult.Explanation;
		Row.PricePoints = ScoreResult.PricePoints;
		Row.VariantPoints = ScoreResult.VariantPoints;
		Row.ColorPoints = ScoreResult.ColorPoints;
		Row.YearPoints = ScoreResult.YearPoints;
		Row.MileagePoints = ScoreResult.MileagePoints;
		Row.AppliedWeight = ScoreResult.AppliedWeight;
		Row.ScoreResult = ScoreResult;
	EndDo;

	MarkDemandSuggestionsIneligible(DemandRef, MatchedVehicles, DemandData.DemandRevision, TriggerRef);
	ResultTable.Sort("Score Desc");

	Return ResultTable;

EndFunction

// Tìm toàn bộ nhu cầu hợp lệ phù hợp với một chiếc xe đang mở bán (M05).
// Dùng chung CheckHardConstraints và CalculateMatchingScore.
//
// Tham số:
//  VehicleRef   - CatalogRef.Vehicles - Xe cần tìm khách hàng phù hợp.
//  VehicleState - Structure/Undefined - Trạng thái xe hiện hành (Status, ListPrice), nếu bỏ trống tự truy vấn.
//
// Trả về:
//  ValueTable - Danh sách nhu cầu phù hợp xếp hạng giảm dần theo Score.
//
Function FindDemandsForVehicle(VehicleRef, VehicleState = Undefined) Export

	ResultTable = NewMatchResultTable();
	If Not ValueIsFilled(VehicleRef) Then
		Return ResultTable;
	EndIf;

	VehicleData = ReadVehicleData(VehicleRef, VehicleState);
	If VehicleData = Undefined Or VehicleData.Status <> Enums.VehicleStatus.Available Then
		Return ResultTable;
	EndIf;

	NowDay = BegOfDay(CurrentSessionDate());

	Query = New Query;
	Query.Text =
	"SELECT
	|	Reservations.Demand AS Demand,
	|	SUM(Reservations.ReservedQuantityBalance) AS ReservedQty
	|INTO ActiveDemandReservations
	|FROM
	|	AccumulationRegister.ActiveReservations.Balance(, ) AS Reservations
	|GROUP BY
	|	Reservations.Demand
	|;
	|
	|////////////////////////////////////////////////////////////////////////////////
	|SELECT
	|	Demands.Ref AS Demand,
	|	Demands.Budget AS Budget,
	|	Demands.MinYear AS MinYear,
	|	Demands.LimitMileage AS LimitMileage,
	|	Demands.MaxMileage AS MaxMileage,
	|	Demands.Transmission AS Transmission,
	|	Demands.MinSeats AS MinSeats,
	|	Demands.PreferredVariant AS PreferredVariant,
	|	Demands.PreferredColor AS PreferredColor,
	|	Demands.DemandRevision AS DemandRevision,
	|	Demands.AssignedEmployee AS AssignedEmployee
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|		INNER JOIN Catalog.PurchaseDemands.AcceptedModels AS Accepted
	|		ON Accepted.Ref = Demands.Ref
	|			AND Accepted.Model = &VehicleModel
	|		LEFT JOIN ActiveDemandReservations AS Reservations
	|		ON Reservations.Demand = Demands.Ref
	|WHERE
	|	NOT Demands.DeletionMark
	|	AND Demands.Budget > 0
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Won)
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Lost)
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Deposited)
	|	AND (Demands.ValidUntil = DATETIME(1, 1, 1) OR Demands.ValidUntil >= &NowDay)
	|	AND ISNULL(Reservations.ReservedQty, 0) = 0";
	Query.SetParameter("VehicleModel", VehicleData.Model);
	Query.SetParameter("NowDay", NowDay);

	ProcessedDemands = New Map;
	Selection = Query.Execute().Select();
	While Selection.Next() Do
		If ProcessedDemands.Get(Selection.Demand) <> Undefined Then
			Continue;
		EndIf;
		ProcessedDemands.Insert(Selection.Demand, True);

		AcceptedModels = New Array;
		AcceptedModels.Add(VehicleData.Model);

		DemandData = New Structure;
		DemandData.Insert("Demand", Selection.Demand);
		DemandData.Insert("Budget", Selection.Budget);
		DemandData.Insert("MinYear", Selection.MinYear);
		DemandData.Insert("LimitMileage", Selection.LimitMileage);
		DemandData.Insert("MaxMileage", Selection.MaxMileage);
		DemandData.Insert("Transmission", Selection.Transmission);
		DemandData.Insert("MinSeats", Selection.MinSeats);
		DemandData.Insert("PreferredVariant", Selection.PreferredVariant);
		DemandData.Insert("PreferredColor", Selection.PreferredColor);
		DemandData.Insert("DemandRevision", Selection.DemandRevision);
		DemandData.Insert("AssignedEmployee", Selection.AssignedEmployee);
		DemandData.Insert("AcceptedModels", AcceptedModels);

		If Not CheckHardConstraints(DemandData, VehicleData) Then
			Continue;
		EndIf;

		ScoreResult = CalculateMatchingScore(DemandData, VehicleData);

		Row = ResultTable.Add();
		Row.Demand = Selection.Demand;
		Row.Vehicle = VehicleRef;
		Row.Score = ScoreResult.Score;
		Row.PriceSnapshot = VehicleData.ListPrice;
		Row.DemandRevision = Selection.DemandRevision;
		Row.Explanation = ScoreResult.Explanation;
		Row.PricePoints = ScoreResult.PricePoints;
		Row.VariantPoints = ScoreResult.VariantPoints;
		Row.ColorPoints = ScoreResult.ColorPoints;
		Row.YearPoints = ScoreResult.YearPoints;
		Row.MileagePoints = ScoreResult.MileagePoints;
		Row.AppliedWeight = ScoreResult.AppliedWeight;
		Row.AssignedEmployee = Selection.AssignedEmployee;
		Row.ScoreResult = ScoreResult;
	EndDo;

	ResultTable.Sort("Score Desc");
	Return ResultTable;

EndFunction

// Làm mới kết quả đối sánh khi tiêu chí hoặc trạng thái nhu cầu thay đổi (M06).
//
// Tham số:
//  DemandRef  - CatalogRef.PurchaseDemands - Nhu cầu vừa thay đổi.
//  TriggerRef - DocumentRef / Undefined    - Chứng từ kích hoạt (nếu có).
//
Procedure RefreshDemand(DemandRef, TriggerRef = Undefined) Export

	If Not ValueIsFilled(DemandRef) Then
		Return;
	EndIf;

	DemandData = ReadDemandData(DemandRef);
	If DemandData <> Undefined And DemandData.IsEligibleForMatching Then
		FindVehiclesForDemand(DemandRef, TriggerRef);
		Return;
	EndIf;

	CloseClosedStatus = False;
	Revision = 0;
	If DemandData <> Undefined Then
		Revision = DemandData.DemandRevision;
		CloseClosedStatus = (DemandData.Stage = Enums.DemandStatus.Won
			Or DemandData.Stage = Enums.DemandStatus.Lost);
	EndIf;

	MarkDemandSuggestionsIneligible(DemandRef, Undefined, Revision, TriggerRef, CloseClosedStatus);

EndProcedure

#EndRegion

#Region Private

Function ReadDemandData(DemandRef, CheckDate = Undefined)

	If Not ValueIsFilled(DemandRef) Then
		Return Undefined;
	EndIf;

	RefDate = ?(ValueIsFilled(CheckDate), BegOfDay(CheckDate), BegOfDay(CurrentSessionDate()));

	Query = New Query;
	Query.Text =
	"SELECT
	|	Demands.Ref AS Ref,
	|	Demands.DeletionMark AS DeletionMark,
	|	Demands.Stage AS Stage,
	|	Demands.ValidUntil AS ValidUntil,
	|	Demands.Budget AS Budget,
	|	Demands.MinYear AS MinYear,
	|	Demands.LimitMileage AS LimitMileage,
	|	Demands.MaxMileage AS MaxMileage,
	|	Demands.Transmission AS Transmission,
	|	Demands.MinSeats AS MinSeats,
	|	Demands.PreferredVariant AS PreferredVariant,
	|	Demands.PreferredColor AS PreferredColor,
	|	Demands.DemandRevision AS DemandRevision,
	|	Demands.AssignedEmployee AS AssignedEmployee
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	Demands.Ref = &DemandRef
	|;
	|
	|////////////////////////////////////////////////////////////////////////////////
	|SELECT
	|	Accepted.Model AS Model
	|FROM
	|	Catalog.PurchaseDemands.AcceptedModels AS Accepted
	|WHERE
	|	Accepted.Ref = &DemandRef
	|;
	|
	|////////////////////////////////////////////////////////////////////////////////
	|SELECT
	|	SUM(Reservations.ReservedQuantityBalance) AS ReservedQuantityBalance
	|FROM
	|	AccumulationRegister.ActiveReservations.Balance(, Demand = &DemandRef) AS Reservations";
	Query.SetParameter("DemandRef", DemandRef);

	Results = Query.ExecuteBatch();
	Header = Results[0].Select();
	If Not Header.Next() Then
		Return Undefined;
	EndIf;

	AcceptedModels = New Array;
	ModelsSel = Results[1].Select();
	While ModelsSel.Next() Do
		If ValueIsFilled(ModelsSel.Model) And AcceptedModels.Find(ModelsSel.Model) = Undefined Then
			AcceptedModels.Add(ModelsSel.Model);
		EndIf;
	EndDo;

	HasActiveDeposit = False;
	ResSel = Results[2].Select();
	If ResSel.Next() And ValueIsFilled(ResSel.ReservedQuantityBalance) And ResSel.ReservedQuantityBalance > 0 Then
		HasActiveDeposit = True;
	EndIf;

	ValidDateOK = (Not ValueIsFilled(Header.ValidUntil) Or Header.ValidUntil >= RefDate);
	StageOK = (Header.Stage <> Enums.DemandStatus.Won
		And Header.Stage <> Enums.DemandStatus.Lost
		And Header.Stage <> Enums.DemandStatus.Deposited);

	IsEligible = (Not Header.DeletionMark)
		And StageOK
		And ValidDateOK
		And Header.Budget > 0
		And AcceptedModels.Count() > 0
		And (Not HasActiveDeposit);

	Data = New Structure;
	Data.Insert("Demand", Header.Ref);
	Data.Insert("Stage", Header.Stage);
	Data.Insert("ValidUntil", Header.ValidUntil);
	Data.Insert("Budget", Header.Budget);
	Data.Insert("MinYear", Header.MinYear);
	Data.Insert("LimitMileage", Header.LimitMileage);
	Data.Insert("MaxMileage", Header.MaxMileage);
	Data.Insert("Transmission", Header.Transmission);
	Data.Insert("MinSeats", Header.MinSeats);
	Data.Insert("PreferredVariant", Header.PreferredVariant);
	Data.Insert("PreferredColor", Header.PreferredColor);
	Data.Insert("DemandRevision", Header.DemandRevision);
	Data.Insert("AssignedEmployee", Header.AssignedEmployee);
	Data.Insert("AcceptedModels", AcceptedModels);
	Data.Insert("HasActiveDeposit", HasActiveDeposit);
	Data.Insert("IsEligibleForMatching", IsEligible);

	Return Data;

EndFunction

Function ReadVehicleData(VehicleRef, VehicleState = Undefined)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Vehicles.Ref AS Vehicle,
	|	Vehicles.DeletionMark AS DeletionMark,
	|	Vehicles.Model AS Model,
	|	Vehicles.Variant AS Variant,
	|	Vehicles.Color AS Color,
	|	Vehicles.ProductionYear AS ProductionYear,
	|	Vehicles.Mileage AS Mileage,
	|	Vehicles.Transmission AS Transmission,
	|	Vehicles.SeatCount AS SeatCount
	|FROM
	|	Catalog.Vehicles AS Vehicles
	|WHERE
	|	Vehicles.Ref = &VehicleRef
	|;
	|
	|////////////////////////////////////////////////////////////////////////////////
	|SELECT
	|	Availability.Status AS Status,
	|	Availability.ListPrice AS ListPrice
	|FROM
	|	InformationRegister.VehicleAvailability.SliceLast(, Vehicle = &VehicleRef) AS Availability";
	Query.SetParameter("VehicleRef", VehicleRef);

	Results = Query.ExecuteBatch();
	VehSel = Results[0].Select();
	If Not VehSel.Next() Or VehSel.DeletionMark Then
		Return Undefined;
	EndIf;

	Status = Enums.VehicleStatus.PendingRelease;
	ListPrice = 0;

	If TypeOf(VehicleState) = Type("Structure") Then
		Status = VehicleState.Status;
		ListPrice = VehicleState.ListPrice;
	Else
		StateSel = Results[1].Select();
		If StateSel.Next() Then
			Status = StateSel.Status;
			ListPrice = StateSel.ListPrice;
		EndIf;
	EndIf;

	Data = New Structure;
	Data.Insert("Vehicle", VehSel.Vehicle);
	Data.Insert("Model", VehSel.Model);
	Data.Insert("Variant", VehSel.Variant);
	Data.Insert("Color", VehSel.Color);
	Data.Insert("ProductionYear", VehSel.ProductionYear);
	Data.Insert("Mileage", VehSel.Mileage);
	Data.Insert("Transmission", VehSel.Transmission);
	Data.Insert("SeatCount", VehSel.SeatCount);
	Data.Insert("Status", Status);
	Data.Insert("ListPrice", ListPrice);

	Return Data;

EndFunction

Procedure MarkDemandSuggestionsIneligible(DemandRef, ExcludeVehicles = Undefined, DemandRevision = 0, TriggerRef = Undefined, CloseRelation = False)

	Query = New Query;
	Query.Text =
	"SELECT
	|	Results.Vehicle AS Vehicle,
	|	Results.Eligible AS Eligible,
	|	Results.RelationStatus AS RelationStatus
	|FROM
	|	InformationRegister.MatchingResults AS Results
	|WHERE
	|	Results.Demand = &DemandRef
	|	AND (Results.Eligible = TRUE OR &CloseRelation = TRUE)";
	Query.SetParameter("DemandRef", DemandRef);
	Query.SetParameter("CloseRelation", CloseRelation);

	Now = CurrentSessionDate();
	Selection = Query.Execute().Select();
	While Selection.Next() Do
		If ExcludeVehicles <> Undefined And ExcludeVehicles.Find(Selection.Vehicle) <> Undefined Then
			Continue;
		EndIf;

		RecordManager = InformationRegisters.MatchingResults.CreateRecordManager();
		RecordManager.Demand = DemandRef;
		RecordManager.Vehicle = Selection.Vehicle;
		RecordManager.Read();
		If Not RecordManager.Selected() Then
			Continue;
		EndIf;

		RecordManager.Eligible = False;
		If DemandRevision > 0 Then
			RecordManager.DemandRevision = DemandRevision;
		EndIf;
		If CloseRelation And RecordManager.RelationStatus <> Enums.MatchRelationStatus.Reserved Then
			RecordManager.RelationStatus = Enums.MatchRelationStatus.Closed;
		EndIf;
		RecordManager.CalculatedAt = Now;
		If ValueIsFilled(TriggerRef) Then
			RecordManager.TriggerRef = TriggerRef;
		EndIf;
		SetPrivilegedMode(True);
		Try
			RecordManager.Write();
		Except
			SetPrivilegedMode(False);
			Raise;
		EndTry;
		SetPrivilegedMode(False);
	EndDo;

EndProcedure

Function NewMatchResultTable()

	Table = New ValueTable;
	Table.Columns.Add("Demand", New TypeDescription("CatalogRef.PurchaseDemands"));
	Table.Columns.Add("Vehicle", New TypeDescription("CatalogRef.Vehicles"));
	Table.Columns.Add("Score", New TypeDescription("Number"));
	Table.Columns.Add("PriceSnapshot", New TypeDescription("Number"));
	Table.Columns.Add("DemandRevision", New TypeDescription("Number"));
	Table.Columns.Add("Explanation", New TypeDescription("String"));
	Table.Columns.Add("PricePoints", New TypeDescription("Number"));
	Table.Columns.Add("VariantPoints", New TypeDescription("Number"));
	Table.Columns.Add("ColorPoints", New TypeDescription("Number"));
	Table.Columns.Add("YearPoints", New TypeDescription("Number"));
	Table.Columns.Add("MileagePoints", New TypeDescription("Number"));
	Table.Columns.Add("AppliedWeight", New TypeDescription("Number"));
	Table.Columns.Add("AssignedEmployee", New TypeDescription("CatalogRef.Employees"));
	Table.Columns.Add("ScoreResult");
	Return Table;

EndFunction

#EndRegion

#EndIf

