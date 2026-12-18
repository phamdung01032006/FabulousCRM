#If Server Or ThickClientOrdinaryApplication Or ExternalConnection Then

#Region EventHandlers

// Khởi tạo nhu cầu mua xe mới (D01).
//
Procedure Filling(FillingData, FillingText, StandardProcessing)

	Now = CurrentSessionDate();
	DefaultDays = Constants.DefaultDemandDays.Get();
	If DefaultDays <= 0 Then
		DefaultDays = 30;
	EndIf;

	If TypeOf(FillingData) = Type("CatalogRef.Customers") And Not ValueIsFilled(Customer) Then
		Customer = FillingData;
	EndIf;

	If Not ValueIsFilled(Stage) Then
		Stage = Enums.DemandStatus.New;
	EndIf;

	If Not ValueIsFilled(AssignedEmployee) Then
		AssignedEmployee = AccessControlService.CurrentEmployee();
	EndIf;

	If Not ValueIsFilled(CreatedAt) Then
		CreatedAt = Now;
	EndIf;

	If Not ValueIsFilled(ValidUntil) Then
		ValidUntil = BegOfDay(Now) + DefaultDays * 86400;
	EndIf;

	If Not ValueIsFilled(Transmission) Then
		Transmission = Enums.TransmissionType.Any;
	EndIf;

	If DemandRevision <= 0 Then
		DemandRevision = 1;
	EndIf;

EndProcedure

// Kiểm tra mỗi khách hàng chỉ có 1 nhu cầu đang mở và tự động tăng DemandRevision (D02, D03).
//
Procedure BeforeWrite(Cancel)
    If Budget <= 0 Then
	    ShowFieldError("Budget", "Ngân sách tối đa (Budget) phải lớn hơn 0.");
	    Cancel = True;
	    Return;
	EndIf;

	If ValueIsFilled(ValidUntil) And ValueIsFilled(CreatedAt) And ValidUntil < BegOfDay(CreatedAt) Then
	    ShowFieldError("ValidUntil", "Ngày hết hạn nhu cầu không được nhỏ hơn ngày tạo.");
	    Cancel = True;
	    Return;
	EndIf;

	If AcceptedModels.Count() = 0 Then
	    ShowFieldError("AcceptedModels", "Vui lòng chọn ít nhất một Dòng xe chấp nhận để hệ thống đối sánh.");
	    Cancel = True;
	    Return;
	EndIf; 

	If DataExchange.Load Then
		Return;
	EndIf;

	If Not AccessControlService.CheckDemandEditor(Ref) Then
		Cancel = True;
		Return;
	EndIf;

	If Not ValueIsFilled(Customer) Then
		ShowFieldError("Customer", "Vui lòng chọn Khách hàng.");
		Cancel = True;
		Return;
	EndIf;

	If Not ValueIsFilled(Stage) Then
		Stage = Enums.DemandStatus.New;
	EndIf;

	If DemandRevision <= 0 Then
		DemandRevision = 1;
	EndIf;

	If Stage = Enums.DemandStatus.Lost And Not ValueIsFilled(LostReason) Then
		ShowFieldError("LostReason", "Vui lòng chọn lý do thất bại (LostReason) khi đóng nhu cầu.");
		Cancel = True;
		Return;
	EndIf;

	// Khóa bảng PurchaseDemands để chống tạo 2 nhu cầu đang mở cùng lúc cho 1 khách
	Lock = New DataLock;
	LockItem = Lock.Add("Catalog.PurchaseDemands");
	LockItem.Mode = DataLockMode.Exclusive;
	Lock.Lock();

	IsOpenStage = (Stage <> Enums.DemandStatus.Won And Stage <> Enums.DemandStatus.Lost);
	If IsOpenStage Then
		OpenDemand = FindAnotherOpenDemand(Customer, Ref);
		If ValueIsFilled(OpenDemand) Then
			ShowFieldError("Customer", StrTemplate(
				"Khách hàng này đang có nhu cầu mở (%1). Mỗi khách chỉ được có 1 nhu cầu đang mở.",
				String(OpenDemand)));
			Cancel = True;
			Return;
		EndIf;
	EndIf;

	// Kiểm tra trùng dòng xe trong AcceptedModels (yêu cầu đã thêm TabularSection AcceptedModels)
	CheckedModels = New Array;
	For Each Row In AcceptedModels Do
		If Not ValueIsFilled(Row.Model) Then
			Continue;
		EndIf;
		If CheckedModels.Find(Row.Model) <> Undefined Then
			ShowFieldError("AcceptedModels", StrTemplate("Dòng xe '%1' bị nhập trùng.", String(Row.Model)));
			Cancel = True;
			Return;
		EndIf;
		CheckedModels.Add(Row.Model);
	EndDo;
    // Tự động sinh Description nếu nhân viên bỏ trống
	If Not ValueIsFilled(Description) Then
		ModelNames = New Array;
		For Each Row In AcceptedModels Do
			If ValueIsFilled(Row.Model) Then
				ModelNames.Add(TrimAll(String(Row.Model)));
			EndIf;
		EndDo;

		DescParts = New Array;
		If ValueIsFilled(Customer) Then
			DescParts.Add(TrimAll(String(Customer)));
		EndIf;
		If ModelNames.Count() > 0 Then
			DescParts.Add(StrConcat(ModelNames, ", "));
		EndIf;
		If Budget > 0 Then
			DescParts.Add(Format(Budget, "NFD=0") + " đ");
		EndIf;

		Description = Left(StrConcat(DescParts, " - "), Metadata().DescriptionLength);
	EndIf;
	// D03: Tăng DemandRevision khi tiêu chí đối sánh hoặc hiệu lực thay đổi
	If Not IsNew() And HasMatchingCriteriaChanged() Then
		DemandRevision = DemandRevision + 1;
	EndIf;
    	AdditionalProperties.Insert("WasNew", IsNew());
EndProcedure

// Tự động tính lại kết quả đối sánh khi nhu cầu thay đổi (D04 -> gọi M06 RefreshDemand).
//
Procedure OnWrite(Cancel)

	If DataExchange.Load Then
		Return;
	EndIf;
    WasNew = False;
	If AdditionalProperties.Property("WasNew", WasNew) And WasNew Then
		OpportunityService.WriteStageHistory(
			Ref,
			Enums.DemandStatus.EmptyRef(),
			Stage,
			"Khởi tạo nhu cầu mới");
	EndIf;
	MatchingService.RefreshDemand(Ref);

EndProcedure

#EndRegion

#Region Private

Function FindAnotherOpenDemand(CustomerRef, CurrentRef)

	Query = New Query;
	Query.Text =
	"SELECT TOP 1
	|	Demands.Ref AS Ref
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	Demands.Customer = &CustomerRef
	|	AND Demands.Ref <> &CurrentRef
	|	AND NOT Demands.DeletionMark
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Won)
	|	AND Demands.Stage <> VALUE(Enum.DemandStatus.Lost)";
	Query.SetParameter("CustomerRef", CustomerRef);
	Query.SetParameter("CurrentRef", CurrentRef);

	Selection = Query.Execute().Select();
	If Selection.Next() Then
		Return Selection.Ref;
	EndIf;

	Return Catalogs.PurchaseDemands.EmptyRef();

EndFunction

Function HasMatchingCriteriaChanged()

	Query = New Query;
	Query.Text =
	"SELECT
	|	Demands.Budget AS Budget,
	|	Demands.MinYear AS MinYear,
	|	Demands.LimitMileage AS LimitMileage,
	|	Demands.MaxMileage AS MaxMileage,
	|	Demands.Transmission AS Transmission,
	|	Demands.MinSeats AS MinSeats,
	|	Demands.PreferredVariant AS PreferredVariant,
	|	Demands.PreferredColor AS PreferredColor,
	|	Demands.ValidUntil AS ValidUntil
	|FROM
	|	Catalog.PurchaseDemands AS Demands
	|WHERE
	|	Demands.Ref = &Ref
	|;
	|
	|////////////////////////////////////////////////////////////////////////////////
	|SELECT
	|	Accepted.Model AS Model
	|FROM
	|	Catalog.PurchaseDemands.AcceptedModels AS Accepted
	|WHERE
	|	Accepted.Ref = &Ref";
	Query.SetParameter("Ref", Ref);

	Results = Query.ExecuteBatch();
	OldHeader = Results[0].Select();
	If Not OldHeader.Next() Then
		Return False;
	EndIf;

	If OldHeader.Budget <> Budget
		Or OldHeader.MinYear <> MinYear
		Or OldHeader.LimitMileage <> LimitMileage
		Or OldHeader.MaxMileage <> MaxMileage
		Or OldHeader.Transmission <> Transmission
		Or OldHeader.MinSeats <> MinSeats
		Or OldHeader.PreferredVariant <> PreferredVariant
		Or OldHeader.PreferredColor <> PreferredColor
		Or OldHeader.ValidUntil <> ValidUntil Then
		Return True;
	EndIf;

	OldModels = New Array;
	OldModelsSel = Results[1].Select();
	While OldModelsSel.Next() Do
		OldModels.Add(OldModelsSel.Model);
	EndDo;

	NewModels = New Array;
	For Each Row In AcceptedModels Do
		If ValueIsFilled(Row.Model) Then
			NewModels.Add(Row.Model);
		EndIf;
	EndDo;

	If OldModels.Count() <> NewModels.Count() Then
		Return True;
	EndIf;

	For Each M In NewModels Do
		If OldModels.Find(M) = Undefined Then
			Return True;
		EndIf;
	EndDo;

	Return False;

EndFunction

Procedure ShowFieldError(FieldName, Text)

	Message = New UserMessage;
	Message.Text = Text;
	Message.Field = FieldName;
	Message.SetData(ThisObject);
	Message.Message();

EndProcedure

#EndRegion

#EndIf
