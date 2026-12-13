#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region Public

// Đọc trạng thái hiện hành (hoặc tại một biên thời điểm) của xe từ VehicleAvailability (RA01).
// Nếu chưa từng có bản ghi mở bán thì trả về PendingRelease.
//
// Tham số:
//  VehicleRef  - CatalogRef.Vehicles         - Xe cần kiểm tra trạng thái.
//  PointInTime - Date / Boundary / Undefined - Thời điểm hoặc Boundary đọc SliceLast (tùy chọn).
//
// Trả về:
//  Structure - Status, ListPrice, ReleaseDate, ChangedBy, HasHistory.
//
Function GetVehicleState(VehicleRef, PointInTime = Undefined) Export

	Result = New Structure;
	Result.Insert("Status", Enums.VehicleStatus.PendingRelease);
	Result.Insert("ListPrice", 0);
	Result.Insert("ReleaseDate", Date(1, 1, 1));
	Result.Insert("ChangedBy", Catalogs.Employees.EmptyRef());
	Result.Insert("HasHistory", False);

	If Not ValueIsFilled(VehicleRef) Then
		Return Result;
	EndIf;

	HasPoint = (TypeOf(PointInTime) = Type("Boundary")) Or ValueIsFilled(PointInTime);
	PeriodParam = ?(HasPoint, "&PointInTime", "");

	Query = New Query;
	Query.Text = StrTemplate(
	"SELECT
	|	Availability.Status AS Status,
	|	Availability.ListPrice AS ListPrice,
	|	Availability.ReleaseDate AS ReleaseDate,
	|	Availability.ChangedBy AS ChangedBy
	|FROM
	|	InformationRegister.VehicleAvailability.SliceLast(%1, Vehicle = &VehicleRef) AS Availability",
	PeriodParam);
	Query.SetParameter("VehicleRef", VehicleRef);
	If HasPoint Then
		Query.SetParameter("PointInTime", PointInTime);
	EndIf;

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Result.Status = Selection.Status;
		Result.ListPrice = Selection.ListPrice;
		Result.ReleaseDate = Selection.ReleaseDate;
		Result.ChangedBy = Selection.ChangedBy;
		Result.HasHistory = True;
	EndIf;

	Return Result;

EndFunction

// Đọc số dư cam kết đặt cọc đang còn hiệu lực từ ActiveReservations (AR01).
//
// Tham số:
//  VehicleRef     - CatalogRef.Vehicles / Undefined       - Lọc theo xe (tùy chọn).
//  DemandRef      - CatalogRef.PurchaseDemands / Undefined - Lọc theo nhu cầu (tùy chọn).
//  BaseDepositRef - DocumentRef.VehicleDeposit / Undefined - Lọc theo phiếu cọc (tùy chọn).
//  PointInTime    - Date / Boundary / Undefined            - Thời điểm hoặc Boundary đọc số dư (tùy chọn).
//
// Trả về:
//  Structure - HasActiveDeposit, ReservedQuantity, DepositAmount, BaseDeposit, Vehicle, Demand, AgreedPrice, ExpiresOn, Customer, Consultant.
//
Function GetActiveDeposit(VehicleRef = Undefined, DemandRef = Undefined, BaseDepositRef = Undefined, PointInTime = Undefined) Export

	Result = New Structure;
	Result.Insert("HasActiveDeposit", False);
	Result.Insert("ReservedQuantity", 0);
	Result.Insert("DepositAmount", 0);
	Result.Insert("BaseDeposit", Documents.VehicleDeposit.EmptyRef());
	Result.Insert("Vehicle", Catalogs.Vehicles.EmptyRef());
	Result.Insert("Demand", Catalogs.PurchaseDemands.EmptyRef());
	Result.Insert("AgreedPrice", 0);
	Result.Insert("ExpiresOn", Date(1, 1, 1));
	Result.Insert("Customer", Catalogs.Customers.EmptyRef());
	Result.Insert("Consultant", Catalogs.Employees.EmptyRef());

	Filters = New Array;
	If ValueIsFilled(VehicleRef) Then
		Filters.Add("Vehicle = &VehicleRef");
	EndIf;
	If ValueIsFilled(DemandRef) Then
		Filters.Add("Demand = &DemandRef");
	EndIf;
	If ValueIsFilled(BaseDepositRef) Then
		Filters.Add("BaseDeposit = &BaseDepositRef");
	EndIf;

	FilterExpr = StrConcat(Filters, " AND ");
	HasPoint = (TypeOf(PointInTime) = Type("Boundary")) Or ValueIsFilled(PointInTime);
	PeriodExpr = ?(HasPoint, "&PointInTime", "");

	Query = New Query;
	Query.Text = StrTemplate(
	"SELECT
	|	Res.Vehicle AS Vehicle,
	|	Res.Demand AS Demand,
	|	Res.BaseDeposit AS BaseDeposit,
	|	Res.ReservedQuantityBalance AS ReservedQuantityBalance,
	|	DepositDoc.DepositAmount AS DepositAmount,
	|	DepositDoc.AgreedPrice AS AgreedPrice,
	|	DepositDoc.ExpiresOn AS ExpiresOn,
	|	DepositDoc.Customer AS Customer,
	|	DepositDoc.Consultant AS Consultant
	|FROM
	|	AccumulationRegister.ActiveReservations.Balance(%1, %2) AS Res
	|		LEFT JOIN Document.VehicleDeposit AS DepositDoc
	|		ON Res.BaseDeposit = DepositDoc.Ref
	|WHERE
	|	Res.ReservedQuantityBalance > 0",
	PeriodExpr, FilterExpr);

	If HasPoint Then
		Query.SetParameter("PointInTime", PointInTime);
	EndIf;
	If ValueIsFilled(VehicleRef) Then
		Query.SetParameter("VehicleRef", VehicleRef);
	EndIf;
	If ValueIsFilled(DemandRef) Then
		Query.SetParameter("DemandRef", DemandRef);
	EndIf;
	If ValueIsFilled(BaseDepositRef) Then
		Query.SetParameter("BaseDepositRef", BaseDepositRef);
	EndIf;

	Selection = Query.Execute().Select();
	TotalQty = 0;
	TotalAmount = 0;
	FirstAssigned = False;

	While Selection.Next() Do
		TotalQty = TotalQty + Selection.ReservedQuantityBalance;
		If ValueIsFilled(Selection.DepositAmount) Then
			TotalAmount = TotalAmount + Selection.DepositAmount;
		EndIf;
		If Not FirstAssigned Then
			Result.BaseDeposit = Selection.BaseDeposit;
			Result.Vehicle = Selection.Vehicle;
			Result.Demand = Selection.Demand;
			Result.AgreedPrice = ?(ValueIsFilled(Selection.AgreedPrice), Selection.AgreedPrice, 0);
			Result.ExpiresOn = ?(ValueIsFilled(Selection.ExpiresOn), Selection.ExpiresOn, Date(1, 1, 1));
			Result.Customer = Selection.Customer;
			Result.Consultant = Selection.Consultant;
			FirstAssigned = True;
		EndIf;
	EndDo;

	Result.ReservedQuantity = TotalQty;
	Result.DepositAmount = TotalAmount;
	Result.HasActiveDeposit = (TotalQty > 0);

	Return Result;

EndFunction

// Thiết lập khóa dữ liệu Managed thống nhất theo Xe và Nhu cầu trong giao dịch Posting.
// Toàn bộ luồng thay đổi nguồn xe và cam kết cọc phải dùng chung quy ước khóa này.
//
// Tham số:
//  VehicleRef - CatalogRef.Vehicles / Undefined       - Xe cần khóa.
//  DemandRef  - CatalogRef.PurchaseDemands / Undefined - Nhu cầu cần khóa.
//
Procedure AcquireVehicleAndDemandLock(VehicleRef = Undefined, DemandRef = Undefined) Export

	Lock = New DataLock;

	If ValueIsFilled(VehicleRef) Then
		ItemAvail = Lock.Add("InformationRegister.VehicleAvailability");
		ItemAvail.Mode = DataLockMode.Exclusive;
		ItemAvail.SetValue("Vehicle", VehicleRef);

		ItemResVeh = Lock.Add("AccumulationRegister.ActiveReservations");
		ItemResVeh.Mode = DataLockMode.Exclusive;
		ItemResVeh.SetValue("Vehicle", VehicleRef);

		ItemVeh = Lock.Add("Catalog.Vehicles");
		ItemVeh.Mode = DataLockMode.Exclusive;
		ItemVeh.SetValue("Ref", VehicleRef);
	EndIf;

	If ValueIsFilled(DemandRef) Then
		ItemResDem = Lock.Add("AccumulationRegister.ActiveReservations");
		ItemResDem.Mode = DataLockMode.Exclusive;
		ItemResDem.SetValue("Demand", DemandRef);

		ItemDem = Lock.Add("Catalog.PurchaseDemands");
		ItemDem.Mode = DataLockMode.Exclusive;
		ItemDem.SetValue("Ref", DemandRef);
	EndIf;

	Lock.Lock();

EndProcedure

// Kiểm tra điều kiện hợp lệ khi mở bán, cập nhật giá hoặc tạm ngừng bán xe (VR03).
//
// Tham số:
//  VehicleRef         - CatalogRef.Vehicles         - Xe cần thao tác.
//  Action             - EnumRef.ReleaseAction       - OpenForSale, UpdatePrice hoặc SuspendSale.
//  ListPrice          - Number                      - Giá niêm yết mới.
//  PapersConfirmed    - Boolean                     - Đã xác nhận hồ sơ giấy tờ trên chứng từ.
//  Reason             - String                      - Lý do đổi giá / ngừng bán.
//  TechnicalConfirmed - Boolean / Undefined         - Xác nhận kỹ thuật trên chứng từ (tùy chọn).
//  PointInTime        - Date / Boundary / Undefined - Thời điểm kiểm tra trạng thái trước đó.
//
// Trả về:
//  Structure - IsValid (Boolean), ErrorMessage (String), CurrentState (Structure).
//
Function ValidateRelease(VehicleRef, Action, ListPrice, PapersConfirmed, Reason = "", TechnicalConfirmed = Undefined, PointInTime = Undefined) Export

	If Not AccessControlService.CheckVehicleEditor(False) Then
		Return ValidationResult(False, "Chỉ Nhân viên nguồn xe hoặc Quản lý mới được phép mở bán / cập nhật nguồn xe.");
	EndIf;

	If Not ValueIsFilled(VehicleRef) Or Not ValueIsFilled(Action) Then
		Return ValidationResult(False, "Chưa chọn Xe hoặc Thao tác nguồn xe.");
	EndIf;

	Query = New Query;
	Query.Text =
	"SELECT
	|	Vehicles.DeletionMark AS DeletionMark,
	|	Vehicles.Color AS Color,
	|	Vehicles.TechnicalCleared AS TechnicalCleared,
	|	Vehicles.PapersCleared AS PapersCleared
	|FROM
	|	Catalog.Vehicles AS Vehicles
	|WHERE
	|	Vehicles.Ref = &VehicleRef";
	Query.SetParameter("VehicleRef", VehicleRef);

	Selection = Query.Execute().Select();
	If Not Selection.Next() Or Selection.DeletionMark Then
		Return ValidationResult(False, "Hồ sơ xe không tồn tại hoặc đã bị đánh dấu xóa.");
	EndIf;

	CurrentState = GetVehicleState(VehicleRef, PointInTime);
	ActiveDep = GetActiveDeposit(VehicleRef, , , PointInTime);

	If Action = Enums.ReleaseAction.OpenForSale Then
		If CurrentState.Status <> Enums.VehicleStatus.PendingRelease
			And CurrentState.Status <> Enums.VehicleStatus.Suspended Then
			Return ValidationResult(False, StrTemplate(
				"Chỉ được mở bán xe đang ở trạng thái Chờ mở bán hoặc Tạm ngừng bán (hiện tại: %1).",
				String(CurrentState.Status)), CurrentState);
		EndIf;

		If ActiveDep.HasActiveDeposit Then
			Return ValidationResult(False, "Xe vẫn đang có cam kết đặt cọc hiệu lực, không thể mở bán.", CurrentState);
		EndIf;

		TechOK = ?(TechnicalConfirmed = Undefined, Selection.TechnicalCleared,
			(TechnicalConfirmed And Selection.TechnicalCleared));
		If Not TechOK Then
			Return ValidationResult(False, "Xe chưa đạt xác nhận kiểm tra kỹ thuật (TechnicalCleared / TechnicalConfirmed).", CurrentState);
		EndIf;

		If Not PapersConfirmed Or Not Selection.PapersCleared Then
			Return ValidationResult(False, "Xe chưa đạt xác nhận hồ sơ pháp lý (PapersConfirmed / PapersCleared).", CurrentState);
		EndIf;

		If Not ValueIsFilled(Selection.Color) Then
			Return ValidationResult(False, "Xe chưa có thông tin Màu sắc (Color) trước khi mở bán.", CurrentState);
		EndIf;

		If ListPrice <= 0 Then
			Return ValidationResult(False, "Giá mở bán (ListPrice) phải lớn hơn 0.", CurrentState);
		EndIf;

	ElsIf Action = Enums.ReleaseAction.UpdatePrice Then
		If CurrentState.Status <> Enums.VehicleStatus.Available Then
			Return ValidationResult(False, "Chỉ được cập nhật giá cho xe đang mở bán (Available).", CurrentState);
		EndIf;
		If ListPrice <= 0 Then
			Return ValidationResult(False, "Giá mới phải lớn hơn 0.", CurrentState);
		EndIf;
		If Not ValueIsFilled(TrimAll(String(Reason))) Then
			Return ValidationResult(False, "Vui lòng nhập lý do cập nhật giá.", CurrentState);
		EndIf;

	ElsIf Action = Enums.ReleaseAction.SuspendSale Then
		If CurrentState.Status <> Enums.VehicleStatus.Available Then
			Return ValidationResult(False, "Chỉ được tạm ngừng bán xe đang ở trạng thái Available.", CurrentState);
		EndIf;
		If Not ValueIsFilled(TrimAll(String(Reason))) Then
			Return ValidationResult(False, "Vui lòng nhập lý do tạm ngừng bán.", CurrentState);
		EndIf;
	EndIf;

	Return ValidationResult(True, "", CurrentState);

EndFunction

// Kiểm tra toàn bộ ràng buộc trước khi ghi sổ đặt cọc xe (VD03).
//
// Tham số:
//  DepositData - Structure - Demand, Customer, Vehicle, AgreedPrice, DepositAmount, ExpiresOn, PaymentEvidence, MoneyConfirmed.
//  PointInTime - Date / Boundary / Undefined - Thời điểm kiểm tra số dư / trạng thái.
//
// Trả về:
//  Structure - IsValid (Boolean), ErrorMessage (String), MinDepositApplied (Number), CurrentState (Structure).
//
Function ValidateDeposit(DepositData, PointInTime = Undefined) Export

	If Not AccessControlService.CheckManagerAction(False) Then
		Return ValidationResult(False, "Chỉ Quản lý kinh doanh (SalesManager) mới có quyền xác nhận và ghi sổ đặt cọc.");
	EndIf;

	If Not ValueIsFilled(DepositData.Demand) Or Not ValueIsFilled(DepositData.Vehicle) Then
		Return ValidationResult(False, "Chứng từ đặt cọc phải chọn đầy đủ Nhu cầu và Xe.");
	EndIf;

	If Not DepositData.MoneyConfirmed Or Not ValueIsFilled(TrimAll(String(DepositData.PaymentEvidence))) Then
		Return ValidationResult(False, "Quản lý phải xác nhận đã nhận tiền cọc (MoneyConfirmed) và nhập tham chiếu chứng từ tiền (PaymentEvidence).");
	EndIf;

	MinDeposit = Constants.MinimumDepositAmount.Get();
	If MinDeposit <= 0 Then
		MinDeposit = 10000000;
	EndIf;

	If DepositData.AgreedPrice <= 0 Then
		Return ValidationResult(False, "Giá thỏa thuận (AgreedPrice) phải lớn hơn 0.");
	EndIf;

	If DepositData.DepositAmount < MinDeposit Then
		Return ValidationResult(False, StrTemplate(
			"Số tiền đặt cọc (%1) không được thấp hơn mức tối thiểu theo chính sách (%2).",
			Format(DepositData.DepositAmount, "NZ=0"), Format(MinDeposit, "NZ=0")));
	EndIf;

	If DepositData.DepositAmount > DepositData.AgreedPrice Then
		Return ValidationResult(False, "Số tiền đặt cọc không được lớn hơn Giá thỏa thuận.");
	EndIf;

	Today = BegOfDay(CurrentSessionDate());
	If Not ValueIsFilled(DepositData.ExpiresOn) Or BegOfDay(DepositData.ExpiresOn) < Today Then
		Return ValidationResult(False, "Hạn đặt cọc (ExpiresOn) không hợp lệ hoặc nhỏ hơn ngày hiện tại.");
	EndIf;

	CurrentState = GetVehicleState(DepositData.Vehicle, PointInTime);
	If CurrentState.Status <> Enums.VehicleStatus.Available Then
		Return ValidationResult(False, StrTemplate(
			"Xe không còn khả dụng để đặt cọc (trạng thái hiện tại: %1).", String(CurrentState.Status)), CurrentState);
	EndIf;

	VehDeposit = GetActiveDeposit(DepositData.Vehicle, , , PointInTime);
	If VehDeposit.HasActiveDeposit Then
		Return ValidationResult(False, "Xe này đã có cam kết đặt cọc khác đang hiệu lực.", CurrentState);
	EndIf;

	DemDeposit = GetActiveDeposit(, DepositData.Demand, , PointInTime);
	If DemDeposit.HasActiveDeposit Then
		Return ValidationResult(False, "Nhu cầu mua xe này đã có cam kết đặt cọc khác đang hiệu lực.", CurrentState);
	EndIf;

	Query = New Query;
	Query.Text =
	"SELECT
	|	Demands.Customer AS Customer,
	|	Demands.Stage AS Stage,
	|	Demands.ValidUntil AS ValidUntil,
	|	Demands.DeletionMark AS DeletionMark
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	Demands.Ref = &DemandRef
	|;
	|
	|////////////////////////////////////////////////////////////////////////////////
	|SELECT
	|	Results.RelationStatus AS RelationStatus
	|FROM
	|	InformationRegister.MatchingResults AS Results
	|WHERE
	|	Results.Demand = &DemandRef
	|	AND Results.Vehicle = &VehicleRef";
	Query.SetParameter("DemandRef", DepositData.Demand);
	Query.SetParameter("VehicleRef", DepositData.Vehicle);

	Results = Query.ExecuteBatch();
	DemSel = Results[0].Select();
	If Not DemSel.Next() Or DemSel.DeletionMark Then
		Return ValidationResult(False, "Nhu cầu mua xe không tồn tại hoặc đã bị xóa.", CurrentState);
	EndIf;

	If ValueIsFilled(DepositData.Customer) And DemSel.Customer <> DepositData.Customer Then
		Return ValidationResult(False, "Khách hàng trên phiếu cọc không khớp với Khách hàng của Nhu cầu.", CurrentState);
	EndIf;

	If DemSel.Stage = Enums.DemandStatus.Deposited
		Or DemSel.Stage = Enums.DemandStatus.Won
		Or DemSel.Stage = Enums.DemandStatus.Lost Then
		Return ValidationResult(False, StrTemplate(
			"Nhu cầu không còn ở trạng thái cho phép đặt cọc (%1).", String(DemSel.Stage)), CurrentState);
	EndIf;

	If ValueIsFilled(DemSel.ValidUntil) And BegOfDay(DemSel.ValidUntil) < Today Then
		Return ValidationResult(False, "Nhu cầu đã hết hạn hiệu lực, cần gia hạn trước khi đặt cọc.", CurrentState);
	EndIf;

	RelSel = Results[1].Select();
	If Not RelSel.Next() Or RelSel.RelationStatus <> Enums.MatchRelationStatus.Interested Then
		Return ValidationResult(False, "Khách hàng phải được ghi nhận Quan tâm (Interested) chiếc xe này trong kết quả đối sánh trước khi đặt cọc.", CurrentState);
	EndIf;

	Out = ValidationResult(True, "", CurrentState);
	Out.Insert("MinDepositApplied", MinDeposit);
	Return Out;

EndFunction

// Kiểm tra điều kiện hợp lệ khi hủy đặt cọc (DC03).
//
// Tham số:
//  CancelData  - Structure - BaseDeposit, Reason, SettlementReference, SettlementConfirmed, DemandContinues, LossReason, ReleaseAgain.
//  PointInTime - Date / Boundary / Undefined - Thời điểm kiểm tra số dư cam kết.
//
// Trả về:
//  Structure - IsValid (Boolean), ErrorMessage (String), DepositInfo (Structure).
//
Function ValidateCancellation(CancelData, PointInTime = Undefined) Export

	If Not AccessControlService.CheckManagerAction(False) Then
		Return ValidationResult(False, "Chỉ Quản lý kinh doanh (SalesManager) mới có quyền xác nhận hủy đặt cọc.");
	EndIf;

	If Not ValueIsFilled(CancelData.BaseDeposit) Then
		Return ValidationResult(False, "Chưa chọn phiếu đặt cọc gốc (BaseDeposit).");
	EndIf;

	If Not CancelData.SettlementConfirmed Or Not ValueIsFilled(TrimAll(String(CancelData.SettlementReference))) Then
		Return ValidationResult(False, "Phải xác nhận đã xử lý tiền cọc (SettlementConfirmed) và nhập tham chiếu xử lý tiền.");
	EndIf;

	If Not ValueIsFilled(TrimAll(String(CancelData.Reason))) Then
		Return ValidationResult(False, "Vui lòng nhập lý do hủy đặt cọc.");
	EndIf;

	If Not CancelData.DemandContinues And Not ValueIsFilled(CancelData.LossReason) Then
		Return ValidationResult(False, "Khi khách không tiếp tục nhu cầu, phải chọn lý do thất bại (LossReason).");
	EndIf;

	DepositInfo = ReadBaseDepositAndBalance(CancelData.BaseDeposit, PointInTime);
	If Not DepositInfo.IsPosted Then
		Return ValidationResult(False, "Phiếu đặt cọc gốc chưa được ghi sổ (Posted).");
	EndIf;

	If DepositInfo.ReservedQuantity <= 0 Then
		Return ValidationResult(False, "Phiếu đặt cọc này đã được hủy hoặc đã hoàn tất bán trước đó (số dư cam kết = 0).");
	EndIf;

	If CancelData.ReleaseAgain Then
		CurrentState = GetVehicleState(DepositInfo.Vehicle, PointInTime);
		If CurrentState.Status <> Enums.VehicleStatus.Reserved Then
			Return ValidationResult(False, StrTemplate(
				"Xe phải đang ở trạng thái Reserved mới có thể mở bán lại khi hủy cọc (hiện tại: %1).",
				String(CurrentState.Status)));
		EndIf;
		If Not DepositInfo.VehicleClearedForSale Then
			Return ValidationResult(False, "Xe hiện chưa đủ điều kiện kỹ thuật / hồ sơ / màu sắc để mở bán lại ngay.");
		EndIf;
	EndIf;

	Out = ValidationResult(True, "");
	Out.Insert("DepositInfo", DepositInfo);
	Return Out;

EndFunction

// Kiểm tra điều kiện hợp lệ khi hoàn tất bán xe (SC03).
//
// Tham số:
//  CompletionData - Structure - BaseDeposit, ActualSalePrice, PaymentReference, PaymentCompleted, HandoverReference, HandoverConfirmed, HandoverAt, Note.
//  PointInTime    - Date / Boundary / Undefined - Thời điểm kiểm tra số dư cam kết.
//
// Trả về:
//  Structure - IsValid (Boolean), ErrorMessage (String), DepositInfo (Structure).
//
Function ValidateCompletion(CompletionData, PointInTime = Undefined) Export

	If Not AccessControlService.CheckManagerAction(False) Then
		Return ValidationResult(False, "Chỉ Quản lý kinh doanh (SalesManager) mới có quyền xác nhận hoàn tất bán.");
	EndIf;

	If Not ValueIsFilled(CompletionData.BaseDeposit) Then
		Return ValidationResult(False, "Chưa chọn phiếu đặt cọc gốc (BaseDeposit).");
	EndIf;

	If Not CompletionData.PaymentCompleted Or Not ValueIsFilled(TrimAll(String(CompletionData.PaymentReference))) Then
		Return ValidationResult(False, "Phải xác nhận đã thanh toán đầy đủ (PaymentCompleted) và nhập PaymentReference.");
	EndIf;

	If Not CompletionData.HandoverConfirmed
		Or Not ValueIsFilled(TrimAll(String(CompletionData.HandoverReference)))
		Or Not ValueIsFilled(CompletionData.HandoverAt) Then
		Return ValidationResult(False, "Phải xác nhận bàn giao xe (HandoverConfirmed), nhập HandoverReference và HandoverAt.");
	EndIf;

	If CompletionData.ActualSalePrice <= 0 Then
		Return ValidationResult(False, "Giá bán thực tế (ActualSalePrice) phải lớn hơn 0.");
	EndIf;

	DepositInfo = ReadBaseDepositAndBalance(CompletionData.BaseDeposit, PointInTime);
	If Not DepositInfo.IsPosted Then
		Return ValidationResult(False, "Phiếu đặt cọc gốc chưa được ghi sổ (Posted).");
	EndIf;

	If DepositInfo.ReservedQuantity <= 0 Then
		Return ValidationResult(False, "Phiếu đặt cọc này không còn hiệu lực (đã hủy hoặc đã hoàn tất bán trước đó).");
	EndIf;

	If CompletionData.ActualSalePrice <> DepositInfo.AgreedPrice
		And Not ValueIsFilled(TrimAll(String(CompletionData.Note))) Then
		Return ValidationResult(False, "Giá bán thực tế khác Giá thỏa thuận trên phiếu cọc, vui lòng giải trình trong Note.");
	EndIf;

	Out = ValidationResult(True, "");
	Out.Insert("DepositInfo", DepositInfo);
	Return Out;

EndFunction

#EndRegion

#Region Private

Function ReadBaseDepositAndBalance(BaseDepositRef, PointInTime = Undefined)

	Info = New Structure;
	Info.Insert("IsPosted", False);
	Info.Insert("ReservedQuantity", 0);
	Info.Insert("Vehicle", Catalogs.Vehicles.EmptyRef());
	Info.Insert("Demand", Catalogs.PurchaseDemands.EmptyRef());
	Info.Insert("Customer", Catalogs.Customers.EmptyRef());
	Info.Insert("Consultant", Catalogs.Employees.EmptyRef());
	Info.Insert("AgreedPrice", 0);
	Info.Insert("DepositAmount", 0);
	Info.Insert("Model", Catalogs.VehicleModels.EmptyRef());
	Info.Insert("Source", Catalogs.LeadSources.EmptyRef());
	Info.Insert("VehicleClearedForSale", False);

	Query = New Query;
	Query.Text =
	"SELECT
	|	Doc.Posted AS Posted,
	|	Doc.DeletionMark AS DeletionMark,
	|	Doc.Vehicle AS Vehicle,
	|	Doc.Demand AS Demand,
	|	Doc.Customer AS Customer,
	|	Doc.Consultant AS Consultant,
	|	Doc.AgreedPrice AS AgreedPrice,
	|	Doc.DepositAmount AS DepositAmount,
	|	Vehicles.Model AS Model,
	|	Vehicles.TechnicalCleared AS TechnicalCleared,
	|	Vehicles.PapersCleared AS PapersCleared,
	|	Vehicles.Color AS Color,
	|	Customers.Source AS Source
	|FROM
	|	Document.VehicleDeposit AS Doc
	|		LEFT JOIN Catalog.Vehicles AS Vehicles
	|		ON Doc.Vehicle = Vehicles.Ref
	|		LEFT JOIN Catalog.Customers AS Customers
	|		ON Doc.Customer = Customers.Ref
	|WHERE
	|	Doc.Ref = &BaseDepositRef";
	Query.SetParameter("BaseDepositRef", BaseDepositRef);

	Selection = Query.Execute().Select();
	If Not Selection.Next() Or Selection.DeletionMark Then
		Return Info;
	EndIf;

	Info.IsPosted = Selection.Posted;
	Info.Vehicle = Selection.Vehicle;
	Info.Demand = Selection.Demand;
	Info.Customer = Selection.Customer;
	Info.Consultant = Selection.Consultant;
	Info.AgreedPrice = Selection.AgreedPrice;
	Info.DepositAmount = Selection.DepositAmount;
	Info.Model = Selection.Model;
	Info.Source = Selection.Source;
	Info.VehicleClearedForSale = Selection.TechnicalCleared
		And Selection.PapersCleared
		And ValueIsFilled(Selection.Color);

	Active = GetActiveDeposit(, , BaseDepositRef, PointInTime);
	Info.ReservedQuantity = Active.ReservedQuantity;

	Return Info;

EndFunction

Function ValidationResult(IsValid, ErrorMessage, CurrentState = Undefined)

	Result = New Structure;
	Result.Insert("IsValid", IsValid);
	Result.Insert("ErrorMessage", ErrorMessage);
	If CurrentState <> Undefined Then
		Result.Insert("CurrentState", CurrentState);
	EndIf;
	Return Result;

EndFunction

#EndRegion

#EndIf
